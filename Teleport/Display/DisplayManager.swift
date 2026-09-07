import AppKit
import CoreGraphics
import Observation

/// Enumerates the connected displays and keeps that list current.
///
/// Geometry always comes from `CGDisplayBounds`, never from `NSScreen.frame`.
/// The two use opposite vertical conventions, and `CGDisplayBounds` already
/// matches the coordinate system used by `CGEvent.location` and
/// `CGWarpMouseCursorPosition`, which removes an entire class of flip bugs.
/// `NSScreen` is consulted only for the localized name and backing scale
/// factor, matched to a display by its `NSScreenNumber` device description.
///
/// Refreshes are event driven: `NSApplication.didChangeScreenParameters`
/// covers connect, disconnect, rearrange, resolution and scaling changes as
/// well as switching the main display, and the workspace wake notification
/// covers the case where a dock reconfigures the layout while asleep.
@Observable
final class DisplayManager {

    private(set) var displays: [DisplayInfo] = []

    /// Called on the main thread after every successful refresh.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var coalesceWorkItem: DispatchWorkItem?

    init() {
        refresh()
        observeSystemChanges()
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: - Enumeration

    func refresh() {
        let newDisplays = Self.currentDisplays()
        guard newDisplays != displays else { return }
        displays = newDisplays

        if Log.isDebugLoggingEnabled {
            Log.debugDisplay("Displays (\(newDisplays.count)):")
            for display in newDisplays {
                Log.debugDisplay("  \(display.debugDescription)")
            }
        }

        onChange?()
    }

    private static func currentDisplays() -> [DisplayInfo] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }

        let screensByID = screenLookup()

        return ids.prefix(Int(count)).compactMap { id -> DisplayInfo? in
            // A display mirroring another one shares its bounds; only the
            // primary of a mirror set is a distinct destination.
            if CGDisplayIsInMirrorSet(id) != 0, CGDisplayMirrorsDisplay(id) != 0 { return nil }
            guard CGDisplayIsActive(id) != 0 else { return nil }

            let bounds = CGDisplayBounds(id)
            guard bounds.width > 0, bounds.height > 0 else { return nil }

            let screen = screensByID[id]
            return DisplayInfo(
                id: id,
                name: screen?.localizedName ?? "Display \(id)",
                bounds: bounds,
                scale: screen?.backingScaleFactor ?? 1.0,
                isMain: CGDisplayIsMain(id) != 0
            )
        }
        .sorted { lhs, rhs in
            if lhs.bounds.minY != rhs.bounds.minY { return lhs.bounds.minY < rhs.bounds.minY }
            if lhs.bounds.minX != rhs.bounds.minX { return lhs.bounds.minX < rhs.bounds.minX }
            return lhs.id < rhs.id
        }
    }

    private static func screenLookup() -> [CGDirectDisplayID: NSScreen] {
        var lookup: [CGDirectDisplayID: NSScreen] = [:]
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? NSNumber else { continue }
            lookup[CGDirectDisplayID(number.uint32Value)] = screen
        }
        return lookup
    }

    // MARK: - System notifications

    private func observeSystemChanges() {
        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleRefresh()
        }

        let wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleRefresh()
        }

        observers = [screenObserver, wakeObserver]
    }

    /// Display reconfiguration emits a burst of notifications. Coalescing them
    /// avoids recomputing geometry several times and, more importantly, avoids
    /// reading half-applied bounds mid-transition.
    private func scheduleRefresh() {
        coalesceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Log.debugDisplay("Display configuration changed")
            self?.refresh()
        }
        coalesceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
    }
}

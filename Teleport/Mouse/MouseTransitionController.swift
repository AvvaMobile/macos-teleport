import CoreGraphics
import Foundation
import QuartzCore

/// Detects a blocked downward cursor movement on the source display and warps
/// the cursor onto the destination display.
///
/// # Why an event tap
///
/// The interesting moment — the user pushing the mouse down while the window
/// server refuses to move the cursor past the display boundary — produces no
/// change in cursor position, so position polling would either miss it or
/// require a high frequency timer. A `CGEventTap` on `mouseMoved` sees every
/// motion event together with its raw HID deltas, which is exactly the signal
/// needed, and costs nothing while the mouse is still.
///
/// # Why listen-only
///
/// The tap is created with `.listenOnly`. Events are never consumed, delayed
/// or rewritten. Everything macOS normally does — including the whole
/// bottom → top transition — keeps happening untouched; this class only
/// *observes* and occasionally calls `CGWarpMouseCursorPosition`. That is the
/// structural guarantee behind the asymmetry requirement: there is no code path
/// through which an upward movement can be modified.
///
/// # Detection
///
/// A transition is performed only when all of the following hold:
///
/// 1. the cursor is on the source display,
/// 2. it is within `edgeThreshold` points of that display's bottom edge,
/// 3. the event carries a downward delta (`deltaY > 0`),
/// 4. the accumulated downward travel inside the edge zone reaches
///    `requiredDownwardTravel` within `accumulatorWindow`,
/// 5. the cursor's X lies outside the natural horizontal overlap with the
///    destination, so macOS would refuse the move.
///
/// Requirement 3 rules out a cursor merely resting on the edge, and requirement
/// 4 rules out pure horizontal travel along it: sliding sideways produces
/// `deltaY == 0` and never accumulates.
///
/// All geometry is in the canonical coordinate system documented on
/// `CursorMapper`.
final class MouseTransitionController {

    // MARK: - Tuning

    /// How close to the bottom edge counts as "pressed against it", in points.
    private let edgeThreshold: CGFloat = 2.0

    /// Downward travel required inside the edge zone before warping. Small
    /// enough to feel immediate, large enough that a single stray delta from
    /// a diagonal flick along the edge does not trigger it.
    private let requiredDownwardTravel: CGFloat = 2.0

    /// Downward deltas older than this are discarded, so intent has to be
    /// expressed as one continuous push rather than accumulated over minutes.
    private let accumulatorWindow: CFTimeInterval = 0.30

    /// Events are ignored for this long after a warp. This absorbs the
    /// synthetic motion event the warp itself produces and any in-flight
    /// events that still carry the old location, which is what would otherwise
    /// cause a warp loop.
    private let suppressionDuration: CFTimeInterval = 0.15

    /// How far below the destination's top edge the cursor lands. Never zero:
    /// landing exactly on the boundary risks bouncing straight back.
    private let landingInset: CGFloat = 4.0

    // MARK: - Shared state

    /// Guards every property read from both the tap thread and the main thread.
    private let lock = NSLock()

    private var pair: DisplayPair?
    private var isActive = false
    private var tapRunLoop: CFRunLoop?

    /// Reported on the main thread when the tap could not be created or was
    /// disabled by the system, so the UI never fails silently.
    var onFailure: ((String) -> Void)?

    // MARK: - Tap-thread-only state

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var accumulatedDownward: CGFloat = 0
    private var lastDownwardTime: CFTimeInterval = 0
    private var suppressUntil: CFTimeInterval = 0

    // MARK: - Lifecycle

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isActive
    }

    /// Installs the event tap on a dedicated run loop thread.
    ///
    /// A private thread keeps the callback away from SwiftUI rendering: a tap
    /// whose callback is delayed can be disabled by the system, and a gaming
    /// mouse can deliver a thousand motion events per second.
    func start() {
        lock.lock()
        guard !isActive else { lock.unlock(); return }
        isActive = true
        lock.unlock()

        let thread = Thread { [weak self] in
            self?.runTapThread()
        }
        thread.name = "com.avvamobile.macos-teleport.event-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Removes the tap and tears the thread down. After this returns, cursor
    /// behaviour is exactly stock macOS again.
    func stop() {
        lock.lock()
        guard isActive else { lock.unlock(); return }
        isActive = false
        let runLoop = tapRunLoop
        lock.unlock()

        if let runLoop {
            CFRunLoopStop(runLoop)
        }
    }

    /// Updates the display pair the transition applies to. Passing `nil`
    /// leaves the tap installed but makes every event a no-op, which is what
    /// happens while no valid vertical arrangement exists.
    func updatePair(_ newPair: DisplayPair?) {
        lock.lock()
        pair = newPair
        lock.unlock()

        if let newPair {
            Log.debugCursor("Active pair: \(newPair.debugDescription)")
        } else {
            Log.debugCursor("No active pair; custom transition inactive")
        }
    }

    // MARK: - Tap thread

    private func runTapThread() {
        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseDragged.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: teleportEventTapCallback,
            userInfo: userInfo
        ) else {
            Log.error("Failed to create event tap (Accessibility permission missing?)")
            lock.lock()
            isActive = false
            lock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.onFailure?("Could not install the mouse event tap. Grant Accessibility permission and try again.")
            }
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            Log.error("Failed to create run loop source for event tap")
            lock.lock()
            isActive = false
            lock.unlock()
            return
        }

        eventTap = tap
        runLoopSource = source

        let runLoop = CFRunLoopGetCurrent()
        lock.lock()
        tapRunLoop = runLoop
        lock.unlock()

        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        Log.important("Event tap installed")

        CFRunLoopRun()

        // Teardown once `stop()` stops the run loop.
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        CFMachPortInvalidate(tap)
        eventTap = nil
        runLoopSource = nil

        lock.lock()
        tapRunLoop = nil
        lock.unlock()

        Log.important("Event tap removed")
    }

    // MARK: - Event handling (tap thread)

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        // The system disables a tap that misbehaves or when input is grabbed.
        // Re-enabling keeps the feature alive without user intervention.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
                Log.important("Event tap re-enabled after being disabled by the system")
            }
            return
        }

        lock.lock()
        let currentPair = pair
        let active = isActive
        lock.unlock()

        guard active, let currentPair else { return }

        let now = CACurrentMediaTime()
        if now < suppressUntil { return }

        let location = event.location
        let source = currentPair.source.bounds
        let destination = currentPair.destination.bounds

        // Requirement 1 and, implicitly, the bottom → top guarantee: anything
        // happening on the destination display is of no interest here.
        guard CursorMapper.contains(source, location) else {
            resetAccumulator()
            return
        }

        // Requirement 2.
        guard CursorMapper.isAgainstBottomEdge(location, of: source, threshold: edgeThreshold) else {
            resetAccumulator()
            return
        }

        // Requirement 3. `deltaY` is positive downwards, matching the canonical
        // coordinate system.
        let deltaY = CGFloat(event.getDoubleValueField(.mouseEventDeltaY))
        guard deltaY > 0 else {
            if deltaY < 0 { resetAccumulator() }
            return
        }

        // Requirement 5, checked before accumulating so that a native
        // transition never leaves stale state behind.
        if CursorMapper.isNativeTransitionPossible(x: location.x, source: source, destination: destination) {
            resetAccumulator()
            return
        }

        // Requirement 4.
        if now - lastDownwardTime > accumulatorWindow {
            accumulatedDownward = 0
        }
        accumulatedDownward += deltaY
        lastDownwardTime = now

        guard accumulatedDownward >= requiredDownwardTravel else {
            Log.debugCursor(
                "Blocked downward push at x=\(Int(location.x)) y=\(Int(location.y))"
                + " accumulated=\(String(format: "%.1f", accumulatedDownward))pt (below threshold)"
            )
            return
        }

        performWarp(from: location, pair: currentPair, now: now)
    }

    private func performWarp(from location: CGPoint, pair: DisplayPair, now: CFTimeInterval) {
        let source = pair.source.bounds
        let destination = pair.destination.bounds

        let target = CursorMapper.destinationPoint(
            sourceX: location.x,
            source: source,
            destination: destination,
            verticalInset: landingInset
        )

        CGWarpMouseCursorPosition(target)

        // After a warp macOS briefly ignores mouse deltas so the cursor can
        // "catch up" with its remembered position. Re-associating the mouse
        // with the cursor cancels that delay, otherwise the pointer appears
        // frozen for roughly a quarter of a second right after the transition.
        CGAssociateMouseAndMouseCursorPosition(1)

        suppressUntil = now + suppressionDuration
        resetAccumulator()

        if Log.isDebugLoggingEnabled {
            let normalized = source.width > 0 ? (location.x - source.minX) / source.width : 0
            Log.debugCursor(
                "Warp \(pair.source.name) -> \(pair.destination.name):"
                + " from (\(Int(location.x)), \(Int(location.y)))"
                + " normalizedX=\(String(format: "%.3f", normalized))"
                + " to (\(Int(target.x)), \(Int(target.y)))"
            )
        }
    }

    private func resetAccumulator() {
        accumulatedDownward = 0
        lastDownwardTime = 0
    }
}

/// C callback trampoline. Listen-only taps ignore the return value, but the
/// event is passed through unchanged regardless so the contract is explicit.
private func teleportEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo {
        let controller = Unmanaged<MouseTransitionController>.fromOpaque(userInfo).takeUnretainedValue()
        controller.handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}

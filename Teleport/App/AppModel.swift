import AppKit
import Observation

/// Ties settings, display state and permissions to the event tap.
///
/// Everything here runs on the main thread; the only cross-thread hand-off is
/// the immutable `DisplayPair` pushed into `MouseTransitionController`.
@Observable
@MainActor
final class AppModel {

    let settings: AppSettings
    let displays: DisplayManager
    let permissions: PermissionManager
    let loginItem: LoginItemManager

    /// The pair currently in effect, or `nil` when no usable arrangement exists.
    private(set) var activePair: DisplayPair?

    /// Set when the manual selection references a display that is gone, or the
    /// selected arrangement is not a valid top/bottom stack.
    private(set) var manualSelectionIssue: String?

    /// Set when the event tap could not be installed.
    private(set) var failureMessage: String?

    @ObservationIgnored private let controller = MouseTransitionController()

    init(
        settings: AppSettings = AppSettings(),
        displays: DisplayManager = DisplayManager(),
        permissions: PermissionManager = PermissionManager(),
        loginItem: LoginItemManager = LoginItemManager()
    ) {
        self.settings = settings
        self.displays = displays
        self.permissions = permissions
        self.loginItem = loginItem

        controller.onFailure = { [weak self] message in
            MainActor.assumeIsolated { self?.failureMessage = message }
        }
        self.displays.onChange = { [weak self] in
            MainActor.assumeIsolated { self?.reconfigure() }
        }
        self.permissions.onChange = { [weak self] _ in
            MainActor.assumeIsolated { self?.reconfigure() }
        }

        reconfigure()
    }

    // MARK: - Status

    /// `true` when the custom transition is actually doing something right now.
    ///
    /// Deliberately derived from observable state only, so SwiftUI re-renders
    /// the menu bar icon as soon as any of it changes.
    var isEffectivelyRunning: Bool {
        settings.isEnabled && permissions.isTrusted && activePair != nil && failureMessage == nil
    }

    var statusSummary: String {
        if !permissions.isTrusted { return "Accessibility permission required" }
        if !settings.isEnabled { return "Disabled" }
        guard let pair = activePair else { return "No vertically stacked displays detected" }
        if !pair.hasBlockedRegion { return "Active — no blocked region in this layout" }
        return "Active"
    }

    var mappingDescription: String {
        guard let pair = activePair else { return "None" }
        return "\(pair.source.name) → \(pair.destination.name)"
    }

    var overlapDescription: String {
        guard let pair = activePair else { return "—" }
        let overlap = Int(pair.nativeOverlapWidth.rounded())
        let width = Int(pair.source.bounds.width.rounded())
        return "\(overlap) pt of \(width) pt native"
    }

    // MARK: - Mutations

    func setEnabled(_ enabled: Bool) {
        settings.isEnabled = enabled
        Log.important("Teleport \(enabled ? "enabled" : "disabled")")
        reconfigure()
    }

    func setPairingMode(_ mode: PairingMode) {
        settings.pairingMode = mode
        reconfigure()
    }

    func setManualSource(_ id: UInt32?) {
        settings.manualSourceID = id
        reconfigure()
    }

    func setManualDestination(_ id: UInt32?) {
        settings.manualDestinationID = id
        reconfigure()
    }

    func setDebugLogging(_ enabled: Bool) {
        settings.isDebugLoggingEnabled = enabled
        if enabled { logCurrentState() }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItem.setEnabled(enabled)
    }

    // MARK: - Wiring

    /// Recomputes the active pair and starts or stops the tap accordingly.
    /// Called on every relevant state change; cheap enough to be unconditional.
    private func reconfigure() {
        manualSelectionIssue = nil

        let list = displays.displays
        var pair: DisplayPair?

        switch settings.pairingMode {
        case .automatic:
            pair = DisplayPair.automaticPair(from: list)

        case .manual:
            pair = DisplayPair.manualPair(
                sourceID: settings.manualSourceID,
                destinationID: settings.manualDestinationID,
                displays: list
            )
            if pair == nil {
                manualSelectionIssue = Self.manualIssueDescription(
                    sourceID: settings.manualSourceID,
                    destinationID: settings.manualDestinationID,
                    displays: list
                )
                // Graceful degradation: keep working with the automatic guess
                // instead of silently doing nothing.
                pair = DisplayPair.automaticPair(from: list)
            }
        }

        activePair = pair
        controller.updatePair(pair)

        let shouldRun = settings.isEnabled && permissions.isTrusted && pair != nil
        if shouldRun {
            failureMessage = nil
            controller.start()
        } else {
            controller.stop()
        }

        Log.debugDisplay(
            "Reconfigured: mode=\(settings.pairingMode.rawValue)"
            + " pair=\(pair?.debugDescription ?? "none")"
            + " running=\(shouldRun)"
        )
    }

    private static func manualIssueDescription(
        sourceID: UInt32?,
        destinationID: UInt32?,
        displays: [DisplayInfo]
    ) -> String {
        guard let sourceID, let destinationID else {
            return "Select a source and a destination display."
        }
        if sourceID == destinationID {
            return "Source and destination must be different displays."
        }
        let ids = Set(displays.map(\.id))
        if !ids.contains(sourceID) || !ids.contains(destinationID) {
            return "A selected display is no longer connected. Using automatic detection."
        }
        return "The destination display is not below the source. Using automatic detection."
    }

    private func logCurrentState() {
        Log.debugDisplay("Displays (\(displays.displays.count)):")
        for display in displays.displays {
            Log.debugDisplay("  \(display.debugDescription)")
        }
        Log.debugDisplay("Active pair: \(activePair?.debugDescription ?? "none")")
    }

    // MARK: - Actions

    func requestPermission() {
        permissions.requestAccess()
    }

    func openAccessibilitySettings() {
        permissions.openSystemSettings()
    }

    func quit() {
        controller.stop()
        NSApplication.shared.terminate(nil)
    }
}

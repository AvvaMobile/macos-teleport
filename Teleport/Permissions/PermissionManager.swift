import AppKit
import ApplicationServices
import Observation

/// Tracks the single permission Teleport needs: **Accessibility**.
///
/// A listen-only `CGEventTap` on mouse-moved events is gated by the
/// Accessibility TCC entry. Input Monitoring covers keyboard taps and raw
/// `IOHIDManager` access, neither of which this app uses, so it is never
/// requested. Warping the cursor with `CGWarpMouseCursorPosition` needs no
/// permission at all.
///
/// macOS provides no notification for TCC changes, so the state is re-checked
/// on a slow timer that runs **only while permission is missing** and stops as
/// soon as it is granted, plus whenever the app becomes active.
@Observable
final class PermissionManager {

    private(set) var isTrusted: Bool

    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    /// Called on the main thread whenever the trust state flips.
    @ObservationIgnored var onChange: ((Bool) -> Void)?

    init() {
        isTrusted = AXIsProcessTrusted()
        observeActivation()
        startPollingIfNeeded()
    }

    deinit {
        pollTimer?.invalidate()
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    /// Re-reads the current trust state and notifies observers if it changed.
    func refresh() {
        let trusted = AXIsProcessTrusted()
        guard trusted != isTrusted else {
            startPollingIfNeeded()
            return
        }
        isTrusted = trusted
        Log.important("Accessibility permission \(trusted ? "granted" : "revoked")")
        startPollingIfNeeded()
        onChange?(trusted)
    }

    /// Shows the system prompt that offers to open the Accessibility pane.
    /// Only ever shown in response to an explicit user action.
    func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        startPollingIfNeeded()
    }

    /// Opens the Accessibility page of System Settings directly.
    func openSystemSettings() {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Change detection

    private func observeActivation() {
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
    }

    /// A 2 second timer is the only recurring work in the app, and it exists
    /// solely because TCC has no change notification. It is invalidated the
    /// moment permission is granted.
    private func startPollingIfNeeded() {
        if isTrusted {
            pollTimer?.invalidate()
            pollTimer = nil
            return
        }
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            if AXIsProcessTrusted() != self.isTrusted {
                self.refresh()
            }
        }
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }
}

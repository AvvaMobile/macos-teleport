import Foundation
import Observation
import ServiceManagement

/// Launch at Login, backed by `SMAppService` (macOS 13+).
///
/// The legacy `LSSharedFileList` and login-item helper approaches are both
/// deprecated and require either a helper bundle or user-approved background
/// items; `SMAppService.mainApp` registers the app itself and is the supported
/// mechanism on the deployment target.
@Observable
final class LoginItemManager {

    private(set) var isEnabled: Bool
    private(set) var lastError: String?

    init() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    /// Registers or unregisters the app. Failures are surfaced in the UI rather
    /// than swallowed, because the most common one — the app not living in
    /// `/Applications` — is fixable by the user.
    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            Log.error("Launch at Login change failed: \(error.localizedDescription)")
        }
        refresh()
    }
}

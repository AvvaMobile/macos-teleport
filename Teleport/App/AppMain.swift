import AppKit
import SwiftUI

/// Menu bar only agent app.
///
/// `LSUIElement` is set in the build settings, so there is no Dock icon and no
/// main window; `MenuBarExtra` provides the entire interface.
@main
struct TeleportApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            // Template images from the asset catalog, so the menu bar tints
            // them for light, dark and highlighted states automatically.
            Image(model.isEffectivelyRunning ? "MenuBarIcon" : "MenuBarIconDisabled")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Exists only to make the agent behaviour explicit and to log startup.
final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        Log.important("Teleport launched")
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

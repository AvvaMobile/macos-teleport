import SwiftUI

/// The entire user interface: a compact panel hanging off the menu bar item.
struct MenuBarView: View {

    @Bindable var model: AppModel
    @State private var isShowingAbout = false

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        Group {
            if isShowingAbout {
                aboutContent
            } else {
                mainContent
            }
        }
        .padding(isShowingAbout ? 20 : 14)
        // About needs more room: it is read, not operated.
        .frame(width: isShowingAbout ? 400 : 320)
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()

            if !model.permissions.isTrusted {
                permissionSection
                Divider()
            }

            if let failure = model.failureMessage {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
            }

            mappingSection
            Divider()
            modeSection

            if model.settings.pairingMode == .manual {
                manualSelectionSection
            }

            Divider()
            optionsSection
            Divider()
            footer
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Teleport").font(.headline)
                Text(model.statusSummary)
                    .font(.caption)
                    .foregroundStyle(model.isEffectivelyRunning ? .secondary : .primary)
            }
            Spacer()
            Toggle(
                "Enabled",
                isOn: Binding(get: { model.settings.isEnabled }, set: { model.setEnabled($0) })
            )
            .labelsHidden()
            .toggleStyle(.switch)
        }
    }

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Accessibility permission not granted", systemImage: "lock.fill")
                .font(.callout.weight(.medium))

            Text("Teleport needs Accessibility permission to observe mouse movement and detect when macOS blocks the cursor at a display edge. It does not read keystrokes and does not modify any events.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Grant Permission…") { model.requestPermission() }
                Button("Open System Settings") { model.openAccessibilitySettings() }
            }
            .controlSize(.small)
        }
    }

    private var mappingSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            labelledRow("Detected mapping", model.mappingDescription)
            labelledRow("Bottom edge", model.overlapDescription)
            labelledRow(
                "Accessibility",
                model.permissions.isTrusted ? "Granted" : "Not granted"
            )
        }
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(
                "Mode",
                selection: Binding(
                    get: { model.settings.pairingMode },
                    set: { model.setPairingMode($0) }
                )
            ) {
                ForEach(PairingMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let issue = model.manualSelectionIssue {
                Text(issue)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var manualSelectionSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            displayPicker(
                title: "Source (top)",
                selection: Binding(
                    get: { model.settings.manualSourceID },
                    set: { model.setManualSource($0) }
                )
            )
            displayPicker(
                title: "Destination (bottom)",
                selection: Binding(
                    get: { model.settings.manualDestinationID },
                    set: { model.setManualDestination($0) }
                )
            )
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(
                "Launch at Login",
                isOn: Binding(
                    get: { model.loginItem.isEnabled },
                    set: { model.setLaunchAtLogin($0) }
                )
            )
            if let error = model.loginItem.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Toggle(
                "Debug Logging",
                isOn: Binding(
                    get: { model.settings.isDebugLoggingEnabled },
                    set: { model.setDebugLogging($0) }
                )
            )
        }
        .toggleStyle(.checkbox)
        .font(.callout)
    }

    private var footer: some View {
        HStack {
            Button("About") { isShowingAbout = true }
            Spacer()
            Button("Quit") { model.quit() }
                .keyboardShortcut("q")
        }
        .controlSize(.small)
    }

    private var aboutContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 64, height: 64)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Teleport").font(.title2.weight(.semibold))
                    Text("Version \(appVersion)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text("Extends the entire bottom edge of your top display to your bottom display. Upward cursor movement is left completely untouched.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                Text("Made by Avva Mobile")
                    .font(.body.weight(.semibold))
                Link("avvamobile.com", destination: URL(string: "https://avvamobile.com")!)
                    .font(.body)
                Text("Copyright © 2025 Avva Mobile. All rights reserved.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                Text("Free for personal and noncommercial use under the PolyForm Noncommercial License 1.0.0. Commercial use requires a separate license.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link("Commercial licensing: info@avvamobile.com",
                     destination: URL(string: "mailto:info@avvamobile.com")!)
                    .font(.body)
                Link("Source code on GitHub",
                     destination: URL(string: "https://github.com/AvvaMobile/macos-teleport")!)
                    .font(.body)
            }

            Divider()

            Label("No data collection. No tracking. No network access.",
                  systemImage: "hand.raised.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Back") { isShowingAbout = false }
                Spacer()
            }
        }
    }

    // MARK: - Helpers

    private func labelledRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.trailing)
        }
    }

    private func displayPicker(title: String, selection: Binding<UInt32?>) -> some View {
        Picker(title, selection: selection) {
            Text("None").tag(UInt32?.none)
            ForEach(model.displays.displays) { display in
                Text(display.displayLabel).tag(UInt32?.some(display.id))
            }
        }
        .font(.callout)
    }
}

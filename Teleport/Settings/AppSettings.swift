import Foundation
import Observation

/// Which pair of displays the transition applies to.
enum PairingMode: String, CaseIterable, Identifiable, Sendable {
    case automatic
    case manual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .manual: "Manual"
        }
    }
}

/// User preferences, persisted in `UserDefaults`.
///
/// Display selections are stored as raw `CGDirectDisplayID` values. They are
/// deliberately treated as a hint: if a stored ID is no longer connected the
/// app reports the selection as unavailable and falls back to automatic
/// detection rather than silently doing nothing.
@Observable
final class AppSettings {

    private enum Key {
        static let enabled = "enabled"
        static let pairingMode = "pairingMode"
        static let manualSourceID = "manualSourceDisplayID"
        static let manualDestinationID = "manualDestinationDisplayID"
        static let debugLogging = "debugLogging"
    }

    @ObservationIgnored private let defaults: UserDefaults

    var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Key.enabled) }
    }

    var pairingMode: PairingMode {
        didSet { defaults.set(pairingMode.rawValue, forKey: Key.pairingMode) }
    }

    var manualSourceID: UInt32? {
        didSet { store(manualSourceID, forKey: Key.manualSourceID) }
    }

    var manualDestinationID: UInt32? {
        didSet { store(manualDestinationID, forKey: Key.manualDestinationID) }
    }

    var isDebugLoggingEnabled: Bool {
        didSet {
            defaults.set(isDebugLoggingEnabled, forKey: Key.debugLogging)
            Log.setDebugLogging(isDebugLoggingEnabled)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // Enabled defaults to `true`: the app does nothing observable until
        // Accessibility permission is granted anyway.
        defaults.register(defaults: [Key.enabled: true])

        isEnabled = defaults.bool(forKey: Key.enabled)
        pairingMode = PairingMode(rawValue: defaults.string(forKey: Key.pairingMode) ?? "") ?? .automatic
        manualSourceID = Self.readID(defaults, Key.manualSourceID)
        manualDestinationID = Self.readID(defaults, Key.manualDestinationID)
        isDebugLoggingEnabled = defaults.bool(forKey: Key.debugLogging)

        Log.setDebugLogging(isDebugLoggingEnabled)
    }

    private func store(_ value: UInt32?, forKey key: String) {
        if let value {
            defaults.set(Int(value), forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func readID(_ defaults: UserDefaults, _ key: String) -> UInt32? {
        guard defaults.object(forKey: key) != nil else { return nil }
        let raw = defaults.integer(forKey: key)
        guard raw > 0, raw <= Int(UInt32.max) else { return nil }
        return UInt32(raw)
    }
}

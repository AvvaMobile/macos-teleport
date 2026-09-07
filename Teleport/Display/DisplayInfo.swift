import CoreGraphics

/// An immutable snapshot of one connected display.
///
/// `bounds` is expressed in the canonical coordinate system documented on
/// `CursorMapper`: CoreGraphics global display space, origin at the top-left
/// of the main display, `+Y` pointing down.
///
/// The type is a plain value with no AppKit dependency so that display
/// selection logic stays unit testable.
struct DisplayInfo: Identifiable, Hashable, Sendable {

    /// `CGDirectDisplayID`. Stable for as long as the display stays connected,
    /// and generally stable across reconnections of the same physical panel,
    /// but never assumed to be: manual selections fall back to automatic mode
    /// when an ID disappears.
    let id: UInt32

    /// Human readable name, e.g. "DELL U2723QE". Falls back to a generated
    /// name when AppKit cannot provide one.
    let name: String

    /// Display frame in canonical (CoreGraphics global) coordinates, in points.
    let bounds: CGRect

    /// Backing scale factor, 1.0 for non-Retina, 2.0 for typical Retina panels.
    /// Only used for diagnostics: all geometry is already in points, so the
    /// mapping is scale independent.
    let scale: CGFloat

    /// `true` for the display that hosts the menu bar and the global origin.
    let isMain: Bool

    /// Name plus resolution, used in the menu bar pickers where two panels of
    /// the same model would otherwise be indistinguishable.
    var displayLabel: String {
        "\(name) — \(Int(bounds.width))×\(Int(bounds.height))"
    }

    /// Compact description used by the debug log.
    var debugDescription: String {
        let origin = "(\(Int(bounds.minX)), \(Int(bounds.minY)))"
        let size = "\(Int(bounds.width))×\(Int(bounds.height))"
        return "#\(id) \(name) origin=\(origin) size=\(size) scale=\(scale)\(isMain ? " main" : "")"
    }
}

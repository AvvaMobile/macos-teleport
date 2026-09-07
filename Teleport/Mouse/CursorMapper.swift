import CoreGraphics

/// Pure geometry for the top → bottom cursor transition.
///
/// # Canonical coordinate system
///
/// Every rectangle and point handled by this type lives in **CoreGraphics
/// global display space**: the origin sits at the top-left corner of the main
/// display, `+X` points right and `+Y` points **down**.
///
/// This is deliberately the *only* coordinate system used inside Teleport,
/// because it is shared by every API involved in the feature:
///
/// - `CGDisplayBounds(_:)` returns display frames in it,
/// - `CGEvent.location` reports the cursor in it,
/// - `CGWarpMouseCursorPosition(_:)` consumes it.
///
/// `NSScreen.frame` uses the opposite convention (origin bottom-left, `+Y` up)
/// and is therefore never used for geometry — only for display names and
/// backing scale factors. See `DisplayManager`.
///
/// Consequently `rect.minY` is the **top** edge of a display and `rect.maxY`
/// is its **bottom** edge.
///
/// This type is intentionally free of AppKit and of any global state so it can
/// be unit tested in isolation.
enum CursorMapper {

    // MARK: - Overlap

    /// The horizontal band, in canonical coordinates, where the two displays
    /// overlap when projected onto the X axis.
    ///
    /// Returns `nil` when the projections merely touch or do not meet at all,
    /// in which case macOS cannot perform any native transition between them.
    static func horizontalOverlap(_ a: CGRect, _ b: CGRect) -> Range<CGFloat>? {
        let lower = max(a.minX, b.minX)
        let upper = min(a.maxX, b.maxX)
        guard upper > lower else { return nil }
        return lower ..< upper
    }

    /// Width of the horizontal overlap, or `0` when there is none.
    static func overlapWidth(_ a: CGRect, _ b: CGRect) -> CGFloat {
        horizontalOverlap(a, b).map { $0.upperBound - $0.lowerBound } ?? 0
    }

    /// `true` when macOS can already move the cursor from `source` to
    /// `destination` at this X coordinate, i.e. the cursor sits inside the
    /// natural geometric overlap of the two displays.
    ///
    /// When this returns `true` Teleport must do nothing at all and let the
    /// system perform its normal transition.
    static func isNativeTransitionPossible(x: CGFloat, source: CGRect, destination: CGRect) -> Bool {
        guard let overlap = horizontalOverlap(source, destination) else { return false }
        return overlap.contains(x)
    }

    // MARK: - Arrangement

    /// `true` when `candidate` sits below `reference` in canonical
    /// coordinates, i.e. its top edge is at or below the other's bottom edge.
    ///
    /// A small tolerance absorbs the rounding that appears with fractional
    /// scaling modes, where a stacked arrangement can be off by a fraction of
    /// a point.
    static func isBelow(_ candidate: CGRect, _ reference: CGRect, tolerance: CGFloat = 2) -> Bool {
        candidate.minY >= reference.maxY - tolerance
    }

    /// Vertical gap between the bottom edge of `upper` and the top edge of
    /// `lower`. Negative values mean the displays overlap vertically.
    static func verticalGap(upper: CGRect, lower: CGRect) -> CGFloat {
        lower.minY - upper.maxY
    }

    // MARK: - Mapping

    /// Maps a cursor X coordinate on the source display to a safe landing
    /// point on the destination display.
    ///
    /// The horizontal position is mapped **proportionally**: a cursor 20% into
    /// the width of the source display lands 20% into the width of the
    /// destination display. The result is then clamped so the cursor always
    /// ends up strictly inside the destination, never on one of its
    /// boundaries, which would risk an immediate bounce back.
    ///
    /// - Parameters:
    ///   - sourceX: cursor X on the source display, canonical coordinates.
    ///   - source: source display bounds.
    ///   - destination: destination display bounds.
    ///   - verticalInset: how far below the destination's top edge to land.
    ///   - horizontalInset: minimum distance kept from the left/right edges.
    static func destinationPoint(
        sourceX: CGFloat,
        source: CGRect,
        destination: CGRect,
        verticalInset: CGFloat = 4,
        horizontalInset: CGFloat = 2
    ) -> CGPoint {
        let normalized: CGFloat
        if source.width > 0 {
            normalized = min(max((sourceX - source.minX) / source.width, 0), 1)
        } else {
            normalized = 0.5
        }

        let projected = destination.minX + normalized * destination.width

        // Keep at least one point of margin on either side. `maxX` is
        // exclusive in display space, so the right-most addressable column is
        // `maxX - 1`.
        let lowerX = destination.minX + horizontalInset
        let upperX = destination.maxX - 1 - horizontalInset
        let x = upperX >= lowerX ? min(max(projected, lowerX), upperX) : destination.midX

        let lowerY = destination.minY + verticalInset
        let upperY = destination.maxY - 1
        let y = upperY >= lowerY ? min(lowerY, upperY) : destination.midY

        return CGPoint(x: x, y: y)
    }

    /// `true` when the cursor is close enough to the bottom edge of `rect` to
    /// be considered pressed against it.
    ///
    /// `CGRect.contains(_:)` treats `maxY` as exclusive, but a cursor clamped
    /// against the bottom of a display reports a coordinate on that very edge
    /// on some configurations, so membership is evaluated manually with an
    /// inclusive bottom edge.
    static func isAgainstBottomEdge(_ point: CGPoint, of rect: CGRect, threshold: CGFloat) -> Bool {
        guard point.x >= rect.minX, point.x < rect.maxX else { return false }
        guard point.y >= rect.minY, point.y <= rect.maxY else { return false }
        return rect.maxY - point.y <= threshold
    }

    /// `true` when `point` lies on the display described by `rect`, with the
    /// bottom and right edges treated inclusively so a clamped cursor still
    /// counts as being on its display.
    static func contains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX
            && point.y >= rect.minY && point.y <= rect.maxY
    }
}

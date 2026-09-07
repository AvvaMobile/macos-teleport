import CoreGraphics

/// A source display whose bottom edge is extended, and the destination display
/// that sits below it.
struct DisplayPair: Equatable, Hashable, Sendable {

    /// The display the user is moving away from. Its entire bottom edge leads
    /// to `destination`.
    let source: DisplayInfo

    /// The display below `source`.
    let destination: DisplayInfo

    /// Width of the band where macOS already transitions natively.
    var nativeOverlapWidth: CGFloat {
        CursorMapper.overlapWidth(source.bounds, destination.bounds)
    }

    /// Vertical distance between the two displays. Usually `0` for a stacked
    /// arrangement in System Settings.
    var verticalGap: CGFloat {
        CursorMapper.verticalGap(upper: source.bounds, lower: destination.bounds)
    }

    /// `true` when the arrangement is one this app can meaningfully improve:
    /// the destination is below the source, and part of the source's bottom
    /// edge is *not* already served by a native transition.
    var hasBlockedRegion: Bool {
        nativeOverlapWidth < source.bounds.width - 1
    }

    var debugDescription: String {
        "\(source.name) -> \(destination.name)"
            + " overlap=\(Int(nativeOverlapWidth))pt gap=\(Int(verticalGap))pt"
    }
}

extension DisplayPair {

    /// Picks the most plausible vertically stacked pair out of the connected
    /// displays.
    ///
    /// A pair qualifies when the candidate destination sits below the
    /// candidate source and the two overlap horizontally at all — without any
    /// overlap macOS offers no transition to extend and warping the cursor
    /// there would be surprising rather than helpful.
    ///
    /// Among the qualifying pairs the one with the smallest vertical gap wins;
    /// ties are broken by the widest native overlap, then the largest source
    /// area, then by display ID so the choice is fully deterministic.
    ///
    /// Returns `nil` when no arrangement qualifies, in which case the custom
    /// transition stays disabled.
    static func automaticPair(from displays: [DisplayInfo]) -> DisplayPair? {
        var best: DisplayPair?
        var bestScore: (gap: CGFloat, overlap: CGFloat, area: CGFloat, sourceID: UInt32, destID: UInt32)?

        for source in displays {
            for destination in displays where destination.id != source.id {
                guard CursorMapper.isBelow(destination.bounds, source.bounds) else { continue }

                let overlap = CursorMapper.overlapWidth(source.bounds, destination.bounds)
                guard overlap > 0 else { continue }

                let gap = abs(CursorMapper.verticalGap(upper: source.bounds, lower: destination.bounds))
                let area = source.bounds.width * source.bounds.height
                let score = (gap: gap, overlap: overlap, area: area, sourceID: source.id, destID: destination.id)

                if let current = bestScore, !isBetter(score, than: current) { continue }

                bestScore = score
                best = DisplayPair(source: source, destination: destination)
            }
        }

        return best
    }

    private static func isBetter(
        _ lhs: (gap: CGFloat, overlap: CGFloat, area: CGFloat, sourceID: UInt32, destID: UInt32),
        than rhs: (gap: CGFloat, overlap: CGFloat, area: CGFloat, sourceID: UInt32, destID: UInt32)
    ) -> Bool {
        if lhs.gap != rhs.gap { return lhs.gap < rhs.gap }
        if lhs.overlap != rhs.overlap { return lhs.overlap > rhs.overlap }
        if lhs.area != rhs.area { return lhs.area > rhs.area }
        if lhs.sourceID != rhs.sourceID { return lhs.sourceID < rhs.sourceID }
        return lhs.destID < rhs.destID
    }

    /// Resolves an explicit user selection against the currently connected
    /// displays.
    ///
    /// Returns `nil` when either display is gone or the arrangement is not a
    /// valid top/bottom stack, so callers can fall back to automatic mode.
    static func manualPair(
        sourceID: UInt32?,
        destinationID: UInt32?,
        displays: [DisplayInfo]
    ) -> DisplayPair? {
        guard let sourceID, let destinationID, sourceID != destinationID else { return nil }
        guard let source = displays.first(where: { $0.id == sourceID }),
              let destination = displays.first(where: { $0.id == destinationID })
        else { return nil }
        guard CursorMapper.isBelow(destination.bounds, source.bounds) else { return nil }
        return DisplayPair(source: source, destination: destination)
    }
}

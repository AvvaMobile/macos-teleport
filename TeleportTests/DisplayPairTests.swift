import CoreGraphics
import XCTest

final class DisplayPairTests: XCTestCase {

    private func display(
        _ id: UInt32,
        _ name: String,
        _ rect: CGRect,
        scale: CGFloat = 2.0,
        isMain: Bool = false
    ) -> DisplayInfo {
        DisplayInfo(id: id, name: name, bounds: rect, scale: scale, isMain: isMain)
    }

    // MARK: - Automatic detection

    func testDetectsWideTopOverNarrowBottom() {
        let top = display(1, "Studio Display", CGRect(x: 0, y: 0, width: 3840, height: 2160), isMain: true)
        let bottom = display(2, "MacBook", CGRect(x: 960, y: 2160, width: 1920, height: 1080))

        let pair = DisplayPair.automaticPair(from: [top, bottom])
        XCTAssertEqual(pair?.source.id, 1)
        XCTAssertEqual(pair?.destination.id, 2)
        XCTAssertEqual(pair?.nativeOverlapWidth, 1920)
        XCTAssertTrue(pair?.hasBlockedRegion ?? false)
    }

    func testDetectionIsIndependentOfInputOrder() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let bottom = display(2, "Bottom", CGRect(x: 960, y: 2160, width: 1920, height: 1080))

        XCTAssertEqual(DisplayPair.automaticPair(from: [bottom, top])?.source.id, 1)
        XCTAssertEqual(DisplayPair.automaticPair(from: [top, bottom])?.source.id, 1)
    }

    func testEqualWidthsStillPairsButHasNoBlockedRegion() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let bottom = display(2, "Bottom", CGRect(x: 0, y: 1080, width: 1920, height: 1080))

        let pair = DisplayPair.automaticPair(from: [top, bottom])
        XCTAssertEqual(pair?.source.id, 1)
        XCTAssertFalse(pair?.hasBlockedRegion ?? true)
    }

    func testBottomWiderThanTop() {
        let top = display(1, "Top", CGRect(x: 960, y: 0, width: 1920, height: 1080))
        let bottom = display(2, "Bottom", CGRect(x: 0, y: 1080, width: 3840, height: 2160))

        let pair = DisplayPair.automaticPair(from: [top, bottom])
        XCTAssertEqual(pair?.source.id, 1)
        XCTAssertFalse(pair?.hasBlockedRegion ?? true)
    }

    func testBottomOffsetLeft() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let bottom = display(2, "Bottom", CGRect(x: -960, y: 2160, width: 1920, height: 1080))

        let pair = DisplayPair.automaticPair(from: [top, bottom])
        XCTAssertEqual(pair?.nativeOverlapWidth, 960)
        XCTAssertTrue(pair?.hasBlockedRegion ?? false)
    }

    func testBottomOffsetRight() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let bottom = display(2, "Bottom", CGRect(x: 2880, y: 2160, width: 1920, height: 1080))

        let pair = DisplayPair.automaticPair(from: [top, bottom])
        XCTAssertEqual(pair?.nativeOverlapWidth, 960)
    }

    func testSideBySideDisplaysProduceNoPair() {
        let left = display(1, "Left", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let right = display(2, "Right", CGRect(x: 1920, y: 0, width: 1920, height: 1080))

        XCTAssertNil(DisplayPair.automaticPair(from: [left, right]))
    }

    func testNoHorizontalOverlapProducesNoPair() {
        // Physically below, but nowhere near: warping there would be surprising
        // and macOS offers no native transition to extend.
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let bottom = display(2, "Bottom", CGRect(x: 3000, y: 1080, width: 1920, height: 1080))

        XCTAssertNil(DisplayPair.automaticPair(from: [top, bottom]))
    }

    func testSingleDisplayProducesNoPair() {
        let only = display(1, "Only", CGRect(x: 0, y: 0, width: 1920, height: 1080), isMain: true)
        XCTAssertNil(DisplayPair.automaticPair(from: [only]))
        XCTAssertNil(DisplayPair.automaticPair(from: []))
    }

    func testThreeDisplaysPrefersTheSmallestVerticalGap() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let middle = display(2, "Middle", CGRect(x: 960, y: 2160, width: 1920, height: 1080))
        let far = display(3, "Far", CGRect(x: 960, y: 3600, width: 1920, height: 1080))

        let pair = DisplayPair.automaticPair(from: [top, middle, far])
        XCTAssertEqual(pair?.source.id, 1)
        XCTAssertEqual(pair?.destination.id, 2)
    }

    func testThreeDisplaysWithSideMonitorIgnoresIt() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let bottom = display(2, "Bottom", CGRect(x: 960, y: 2160, width: 1920, height: 1080))
        let side = display(3, "Side", CGRect(x: -1920, y: 0, width: 1920, height: 1080))

        let pair = DisplayPair.automaticPair(from: [top, bottom, side])
        XCTAssertEqual(pair?.source.id, 1)
        XCTAssertEqual(pair?.destination.id, 2)
    }

    func testDetectionIsDeterministicForAmbiguousLayouts() {
        // Two identical candidate destinations directly below the source.
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let a = display(7, "A", CGRect(x: 0, y: 2160, width: 1920, height: 1080))
        let b = display(3, "B", CGRect(x: 1920, y: 2160, width: 1920, height: 1080))

        let first = DisplayPair.automaticPair(from: [top, a, b])
        let second = DisplayPair.automaticPair(from: [top, b, a])
        XCTAssertEqual(first, second)
        XCTAssertEqual(first?.destination.id, 3)
    }

    func testNegativeGlobalCoordinates() {
        let top = display(1, "Top", CGRect(x: -1920, y: -1440, width: 2560, height: 1440))
        let bottom = display(2, "Bottom", CGRect(x: 0, y: 0, width: 1440, height: 900), isMain: true)

        let pair = DisplayPair.automaticPair(from: [top, bottom])
        XCTAssertEqual(pair?.source.id, 1)
        XCTAssertEqual(pair?.destination.id, 2)
        XCTAssertEqual(pair?.nativeOverlapWidth, 640)
    }

    // MARK: - Manual selection

    func testManualPairResolves() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let bottom = display(2, "Bottom", CGRect(x: 960, y: 2160, width: 1920, height: 1080))

        let pair = DisplayPair.manualPair(sourceID: 1, destinationID: 2, displays: [top, bottom])
        XCTAssertEqual(pair?.source.id, 1)
        XCTAssertEqual(pair?.destination.id, 2)
    }

    func testManualPairRejectsInvertedArrangement() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        let bottom = display(2, "Bottom", CGRect(x: 960, y: 2160, width: 1920, height: 1080))

        XCTAssertNil(DisplayPair.manualPair(sourceID: 2, destinationID: 1, displays: [top, bottom]))
    }

    func testManualPairRejectsMissingDisplay() {
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 3840, height: 2160))
        XCTAssertNil(DisplayPair.manualPair(sourceID: 1, destinationID: 99, displays: [top]))
        XCTAssertNil(DisplayPair.manualPair(sourceID: nil, destinationID: 1, displays: [top]))
        XCTAssertNil(DisplayPair.manualPair(sourceID: 1, destinationID: 1, displays: [top]))
    }

    func testManualPairAllowsNonOverlappingDisplays() {
        // The user explicitly asked for it, so honour it even though automatic
        // detection would have rejected the layout.
        let top = display(1, "Top", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let bottom = display(2, "Bottom", CGRect(x: 3000, y: 1080, width: 1920, height: 1080))

        let pair = DisplayPair.manualPair(sourceID: 1, destinationID: 2, displays: [top, bottom])
        XCTAssertNotNil(pair)
        XCTAssertEqual(pair?.nativeOverlapWidth, 0)
    }
}

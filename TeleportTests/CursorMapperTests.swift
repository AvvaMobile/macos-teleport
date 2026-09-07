import CoreGraphics
import XCTest

/// All rectangles use the canonical coordinate system: origin top-left of the
/// main display, +Y downwards. `minY` is a display's top edge, `maxY` its
/// bottom edge.
final class CursorMapperTests: XCTestCase {

    // A 3840x2160 display at the origin, with a 1920x1080 display centred
    // beneath it. Bottom display spans x = 960 ..< 2880.
    private let topWide = CGRect(x: 0, y: 0, width: 3840, height: 2160)
    private let bottomNarrow = CGRect(x: 960, y: 2160, width: 1920, height: 1080)

    // MARK: - Overlap

    func testPartialOverlap() {
        let overlap = CursorMapper.horizontalOverlap(topWide, bottomNarrow)
        XCTAssertEqual(overlap?.lowerBound, 960)
        XCTAssertEqual(overlap?.upperBound, 2880)
        XCTAssertEqual(CursorMapper.overlapWidth(topWide, bottomNarrow), 1920)
    }

    func testFullOverlapWhenWidthsMatch() {
        let bottom = CGRect(x: 0, y: 2160, width: 3840, height: 1080)
        XCTAssertEqual(CursorMapper.overlapWidth(topWide, bottom), 3840)
        XCTAssertEqual(CursorMapper.horizontalOverlap(topWide, bottom)?.lowerBound, 0)
    }

    func testNoOverlapReturnsNil() {
        let bottom = CGRect(x: 4000, y: 2160, width: 1920, height: 1080)
        XCTAssertNil(CursorMapper.horizontalOverlap(topWide, bottom))
        XCTAssertEqual(CursorMapper.overlapWidth(topWide, bottom), 0)
    }

    func testTouchingEdgesAreNotAnOverlap() {
        let bottom = CGRect(x: 3840, y: 2160, width: 1920, height: 1080)
        XCTAssertNil(CursorMapper.horizontalOverlap(topWide, bottom))
    }

    func testBottomDisplayWiderThanTop() {
        let top = CGRect(x: 960, y: 0, width: 1920, height: 1080)
        let bottom = CGRect(x: 0, y: 1080, width: 3840, height: 2160)
        // The narrower top display is fully covered, so nothing is ever blocked.
        XCTAssertEqual(CursorMapper.overlapWidth(top, bottom), 1920)
        XCTAssertTrue(CursorMapper.isNativeTransitionPossible(x: 960, source: top, destination: bottom))
        XCTAssertTrue(CursorMapper.isNativeTransitionPossible(x: 2879, source: top, destination: bottom))
    }

    func testTinyOverlap() {
        let bottom = CGRect(x: 3839, y: 2160, width: 1920, height: 1080)
        XCTAssertEqual(CursorMapper.overlapWidth(topWide, bottom), 1)
        XCTAssertTrue(CursorMapper.isNativeTransitionPossible(x: 3839, source: topWide, destination: bottom))
        XCTAssertFalse(CursorMapper.isNativeTransitionPossible(x: 3838, source: topWide, destination: bottom))
    }

    // MARK: - Native transition region

    func testNativeRegionBoundaries() {
        // Inside the overlap macOS handles the move itself.
        XCTAssertTrue(CursorMapper.isNativeTransitionPossible(x: 960, source: topWide, destination: bottomNarrow))
        XCTAssertTrue(CursorMapper.isNativeTransitionPossible(x: 1920, source: topWide, destination: bottomNarrow))
        XCTAssertTrue(CursorMapper.isNativeTransitionPossible(x: 2879, source: topWide, destination: bottomNarrow))

        // Outside it, macOS blocks and Teleport intervenes.
        XCTAssertFalse(CursorMapper.isNativeTransitionPossible(x: 959, source: topWide, destination: bottomNarrow))
        XCTAssertFalse(CursorMapper.isNativeTransitionPossible(x: 2880, source: topWide, destination: bottomNarrow))
        XCTAssertFalse(CursorMapper.isNativeTransitionPossible(x: 0, source: topWide, destination: bottomNarrow))
        XCTAssertFalse(CursorMapper.isNativeTransitionPossible(x: 3839, source: topWide, destination: bottomNarrow))
    }

    func testNoOverlapMeansNoNativeTransitionAnywhere() {
        let bottom = CGRect(x: 4000, y: 2160, width: 1920, height: 1080)
        for x in stride(from: CGFloat(0), through: 3839, by: 320) {
            XCTAssertFalse(CursorMapper.isNativeTransitionPossible(x: x, source: topWide, destination: bottom))
        }
    }

    // MARK: - Proportional mapping

    func testProportionalMappingAtLeftEdge() {
        let point = CursorMapper.destinationPoint(sourceX: 0, source: topWide, destination: bottomNarrow)
        XCTAssertEqual(point.x, 962, accuracy: 0.001)   // clamped by the 2 pt inset
        XCTAssertEqual(point.y, 2164, accuracy: 0.001)  // 4 pt below the top edge
    }

    func testProportionalMappingAtCentre() {
        let point = CursorMapper.destinationPoint(sourceX: 1920, source: topWide, destination: bottomNarrow)
        XCTAssertEqual(point.x, 1920, accuracy: 0.001)
    }

    func testProportionalMappingAtRightEdge() {
        let point = CursorMapper.destinationPoint(sourceX: 3839, source: topWide, destination: bottomNarrow)
        // 3839/3840 of the destination width, clamped to maxX - 1 - inset.
        XCTAssertEqual(point.x, 2877, accuracy: 0.001)
        XCTAssertLessThan(point.x, bottomNarrow.maxX)
    }

    func testProportionalMappingIsLinear() {
        let quarter = CursorMapper.destinationPoint(sourceX: 960, source: topWide, destination: bottomNarrow)
        XCTAssertEqual(quarter.x, 960 + 480, accuracy: 0.001)

        let threeQuarters = CursorMapper.destinationPoint(sourceX: 2880, source: topWide, destination: bottomNarrow)
        XCTAssertEqual(threeQuarters.x, 960 + 1440, accuracy: 0.001)
    }

    func testMappingClampsOutOfRangeInput() {
        let left = CursorMapper.destinationPoint(sourceX: -500, source: topWide, destination: bottomNarrow)
        XCTAssertGreaterThanOrEqual(left.x, bottomNarrow.minX)

        let right = CursorMapper.destinationPoint(sourceX: 9999, source: topWide, destination: bottomNarrow)
        XCTAssertLessThan(right.x, bottomNarrow.maxX)
    }

    func testMappingAlwaysLandsInsideDestination() {
        for x in stride(from: CGFloat(-100), through: 4000, by: 37) {
            let point = CursorMapper.destinationPoint(sourceX: x, source: topWide, destination: bottomNarrow)
            XCTAssertGreaterThan(point.x, bottomNarrow.minX)
            XCTAssertLessThan(point.x, bottomNarrow.maxX)
            XCTAssertGreaterThan(point.y, bottomNarrow.minY)
            XCTAssertLessThan(point.y, bottomNarrow.maxY)
        }
    }

    func testMappingNeverLandsOnTheBoundary() {
        let point = CursorMapper.destinationPoint(sourceX: 0, source: topWide, destination: bottomNarrow)
        XCTAssertNotEqual(point.y, bottomNarrow.minY)
    }

    // MARK: - Negative global coordinates

    func testNegativeCoordinates() {
        // Main display is the bottom one, so the top display has a negative Y
        // and the whole arrangement extends to negative X.
        let top = CGRect(x: -1920, y: -1440, width: 2560, height: 1440)
        let bottom = CGRect(x: 0, y: 0, width: 1440, height: 900)

        XCTAssertEqual(CursorMapper.overlapWidth(top, bottom), 640)
        XCTAssertTrue(CursorMapper.isBelow(bottom, top))
        XCTAssertFalse(CursorMapper.isNativeTransitionPossible(x: -1920, source: top, destination: bottom))
        XCTAssertTrue(CursorMapper.isNativeTransitionPossible(x: 100, source: top, destination: bottom))

        let point = CursorMapper.destinationPoint(sourceX: -1920, source: top, destination: bottom)
        XCTAssertEqual(point.x, 2, accuracy: 0.001)
        XCTAssertEqual(point.y, 4, accuracy: 0.001)
    }

    func testMixedScalingIsIrrelevantBecauseGeometryIsInPoints() {
        // A 5K Retina panel and a 1080p panel produce point sizes that differ
        // from their pixel sizes; the mapping only ever sees points.
        let retina = CGRect(x: 0, y: 0, width: 2560, height: 1440)   // 5120x2880 px
        let hd = CGRect(x: 320, y: 1440, width: 1920, height: 1080)  // 1920x1080 px

        let point = CursorMapper.destinationPoint(sourceX: 1280, source: retina, destination: hd)
        XCTAssertEqual(point.x, 320 + 960, accuracy: 0.001)
    }

    // MARK: - Arrangement helpers

    func testIsBelow() {
        XCTAssertTrue(CursorMapper.isBelow(bottomNarrow, topWide))
        XCTAssertFalse(CursorMapper.isBelow(topWide, bottomNarrow))
    }

    func testIsBelowToleratesFractionalGaps() {
        let bottom = CGRect(x: 960, y: 2159.5, width: 1920, height: 1080)
        XCTAssertTrue(CursorMapper.isBelow(bottom, topWide))
    }

    func testSideBySideIsNotBelow() {
        let right = CGRect(x: 3840, y: 0, width: 1920, height: 1080)
        XCTAssertFalse(CursorMapper.isBelow(right, topWide))
    }

    func testVerticalGap() {
        XCTAssertEqual(CursorMapper.verticalGap(upper: topWide, lower: bottomNarrow), 0)
        let detached = CGRect(x: 960, y: 2400, width: 1920, height: 1080)
        XCTAssertEqual(CursorMapper.verticalGap(upper: topWide, lower: detached), 240)
    }

    // MARK: - Edge detection

    func testAgainstBottomEdge() {
        XCTAssertTrue(CursorMapper.isAgainstBottomEdge(CGPoint(x: 100, y: 2160), of: topWide, threshold: 2))
        XCTAssertTrue(CursorMapper.isAgainstBottomEdge(CGPoint(x: 100, y: 2159), of: topWide, threshold: 2))
        XCTAssertFalse(CursorMapper.isAgainstBottomEdge(CGPoint(x: 100, y: 2000), of: topWide, threshold: 2))
        XCTAssertFalse(CursorMapper.isAgainstBottomEdge(CGPoint(x: 5000, y: 2160), of: topWide, threshold: 2))
    }

    func testContainsTreatsBottomEdgeInclusively() {
        XCTAssertTrue(CursorMapper.contains(topWide, CGPoint(x: 0, y: 2160)))
        XCTAssertFalse(CursorMapper.contains(topWide, CGPoint(x: 0, y: 2161)))
        XCTAssertFalse(CursorMapper.contains(topWide, CGPoint(x: -1, y: 100)))
    }
}

import XCTest
@testable import AuphenCore

final class RenderingTests: XCTestCase {
    func testBezierGeneratorProducesCurveWithExpectedBounds() {
        let path = BezierGenerator().path(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 50))
        let bounds = path.boundingBoxOfPath

        XCTAssertLessThanOrEqual(bounds.minX, 0)
        XCTAssertLessThanOrEqual(bounds.minY, 0)
        XCTAssertGreaterThanOrEqual(bounds.maxX, 100)
        XCTAssertGreaterThanOrEqual(bounds.maxY, 50)
    }
}

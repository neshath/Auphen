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

    private let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
    private let dial = CGPoint(x: 600, y: 400)

    private func distance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        hypot(max(a.minX - b.maxX, b.minX - a.maxX, 0), max(a.minY - b.maxY, b.minY - a.maxY, 0))
    }

    func testNamesNeverSitOnOrNearerToAnotherButton() {
        // Toolbars of icons and of wide buttons, above, beside and below the dial, at the edge and stacked.
        for (width, gap) in [(28.0, 4.0), (62.0, 8.0), (62.0, 100.0), (150.0, 30.0)] {
            for y in [2.0, 110.0, 390.0, 700.0, 770.0] {
                for rows in 1...2 {
                    let buttons = (0..<rows).flatMap { row in
                        (0..<6).map { CGRect(x: 20 + Double($0) * (width + gap), y: y - Double(row) * 34, width: width, height: 28) }
                    }
                    for first in buttons.indices {
                        var placer = LabelPlacer(bounds: screen, buttons: buttons)
                        var placed: [CGRect] = []
                        for (step, nameWidth) in [70.0, 180.0, 270.0].enumerated() {
                            let owner = (first + step) % buttons.count
                            let size = CGSize(width: nameWidth, height: 25)
                            guard let name = placer.placeName(size, for: buttons[owner], dial: dial) else { continue }
                            let own = distance(name, buttons[owner])
                            XCTAssertTrue(screen.contains(name))
                            XCTAssertGreaterThan(own, 0, "a button is covered by its own name")
                            for (index, other) in buttons.enumerated() where index != owner {
                                XCTAssertGreaterThanOrEqual(distance(name, other), own - 0.001, "nearer to another button")
                            }
                            XCTAssertTrue(placed.allSatisfy { distance(name, $0) > 0 }, "names overlap")
                            placed.append(name)
                        }
                    }
                }
            }
        }
    }

    func testNamesInAToolbarGoAboveTheirButton() throws {
        let buttons = (0..<5).map { CGRect(x: 40 + Double($0) * 40, y: 660, width: 32, height: 32) }
        var placer = LabelPlacer(bounds: screen, buttons: buttons)
        let name = try XCTUnwrap(placer.placeName(CGSize(width: 90, height: 25), for: buttons[2], dial: dial))
        XCTAssertGreaterThan(name.minY, buttons[2].maxY)
        XCTAssertEqual(name.midX, buttons[2].midX, accuracy: 1)
    }

    func testAButtonInsideAListRowStillGetsItsName() throws {
        let rows = (0..<3).map { CGRect(x: 700, y: 600 - Double($0) * 40, width: 400, height: 40) }
        let star = CGRect(x: 1060, y: 566, width: 28, height: 28)
        var placer = LabelPlacer(bounds: screen, buttons: rows + [star])
        let name = try XCTUnwrap(placer.placeName(CGSize(width: 70, height: 25), for: star, dial: dial))
        XCTAssertTrue(rows[1].contains(name), "the name stays in its own row")
    }

    func testTheSelectedCardLeavesAToolbarAtTheTopOfTheScreenVisible() {
        let buttons = (0..<6).map { CGRect(x: 40 + Double($0) * 70, y: 756, width: 62, height: 28) }
        for button in buttons {
            var placer = LabelPlacer(bounds: screen, buttons: buttons)
            let card = placer.placeCard(CGSize(width: 155, height: 58), for: button, dial: dial)
            XCTAssertTrue(screen.contains(card))
            XCTAssertTrue(buttons.allSatisfy { distance(card, $0) > 0 }, "the card hides a button")
        }
    }
}

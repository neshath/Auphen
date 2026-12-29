import XCTest
@testable import AuphenCore

final class TargetRankerTests: XCTestCase {
    func testTargetRankerPrefersNearbyDirectionalTarget() {
        let targetA = AXTarget(snapshot: AXTargetSnapshot(
            pid: 100,
            bundleIdentifier: "Example",
            frame: CGRect(x: 120, y: 100, width: 40, height: 40),
            role: "AXButton",
            title: "Near",
            identifier: "near",
            enabled: true
        ), element: nil)

        let targetB = AXTarget(snapshot: AXTargetSnapshot(
            pid: 100,
            bundleIdentifier: "Example",
            frame: CGRect(x: 500, y: 500, width: 40, height: 40),
            role: "AXButton",
            title: "Far",
            identifier: "far",
            enabled: true
        ), element: nil)

        let sample = MotionSample(
            timestamp: 1,
            position: CGPoint(x: 100, y: 120),
            velocity: CGVector(dx: 800, dy: 0),
            acceleration: .zero,
            jerk: .zero
        )

        let context = RankingContext(
            cursorPosition: CGPoint(x: 100, y: 120),
            velocity: sample.velocity,
            preferredRoles: ["AXButton"],
            activationRadius: 300
        )

        let results = TargetRanker().rank(targets: [targetA, targetB], context: context, sample: sample)

        XCTAssertEqual(results.first?.targetID, targetA.id)
        XCTAssertGreaterThan(results.first?.score ?? 0, results.last?.score ?? 0)
    }

    func testPointerSnapPicksTheControlUnderThePointer() {
        let targets = [makeTarget("bold", x: 100), makeTarget("italic", x: 140)]
        let selector = PointerSnapSelector()

        XCTAssertEqual(selector.select(from: targets, pointer: CGPoint(x: 154, y: 114), currentTargetID: nil)?.id, targets[1].id)
        XCTAssertNil(selector.select(from: targets, pointer: CGPoint(x: 400, y: 400), currentTargetID: nil))
    }

    func testPointerSnapKeepsCurrentTargetThroughSmallShakes() {
        let targets = [makeTarget("bold", x: 100), makeTarget("italic", x: 140)]
        let selector = PointerSnapSelector()

        // The controls span x 100-128 and 140-168.
        XCTAssertEqual(selector.select(from: targets, pointer: CGPoint(x: 138, y: 114), currentTargetID: targets[0].id)?.id, targets[0].id)
        XCTAssertEqual(selector.select(from: targets, pointer: CGPoint(x: 150, y: 114), currentTargetID: targets[0].id)?.id, targets[1].id)
    }

    func testPointerSnapPrefersNestedControlOverContainers() {
        let page = makeTarget("page", role: "AXWebArea", x: 0, y: 0, width: 1_000, height: 800)
        let row = makeTarget("row", role: "AXRow", x: 50, y: 90, width: 400, height: 50)
        let link = makeTarget("link", role: "AXLink", x: 100, y: 100, width: 80, height: 28)
        let selected = PointerSnapSelector().select(from: [page, row, link], pointer: CGPoint(x: 120, y: 110), currentTargetID: row.id)

        XCTAssertEqual(selected?.id, link.id)
    }

    func testOnlyTargetsThatWereFoundAreOffered() {
        XCTAssertTrue(TargetGraph.merge(accessibilityTargets: [], visualTargets: []).isEmpty, "nothing is made up for an app without buttons")

        let button = makeTarget("Save", x: 100)
        let itsLabel = makeTarget("Save", x: 104, source: .visual)
        let otherLabel = makeTarget("Export", x: 300, source: .visual)
        let merged = TargetGraph.merge(accessibilityTargets: [button], visualTargets: [itsLabel, otherLabel])
        XCTAssertEqual(merged.map(\.id), [button.id, otherLabel.id])
    }

    private func makeTarget(
        _ name: String,
        role: String = "AXButton",
        x: CGFloat,
        y: CGFloat = 100,
        width: CGFloat = 28,
        height: CGFloat = 28,
        source: TargetSource = .accessibility
    ) -> AXTarget {
        AXTarget(snapshot: AXTargetSnapshot(
            pid: 100,
            bundleIdentifier: "Example",
            frame: CGRect(x: x, y: y, width: width, height: height),
            role: role,
            title: name,
            identifier: name,
            enabled: true,
            source: source
        ), element: nil)
    }
}

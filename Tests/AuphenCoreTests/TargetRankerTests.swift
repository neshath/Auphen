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
}

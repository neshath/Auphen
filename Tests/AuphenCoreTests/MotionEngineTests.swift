import XCTest
@testable import AuphenCore

final class MotionEngineTests: XCTestCase {
    func testMotionEngineComputesVelocityAndPrediction() {
        let engine = MotionEngine()
        _ = engine.process(position: CGPoint(x: 0, y: 0), timestamp: 0)
        let snapshot = engine.process(position: CGPoint(x: 20, y: 10), timestamp: 0.1)

        XCTAssertEqual(snapshot.sample.velocity.dx, 200, accuracy: 0.001)
        XCTAssertEqual(snapshot.sample.velocity.dy, 100, accuracy: 0.001)

        let prediction = PredictionEngine(horizon: 0.1).predict(from: snapshot.sample)
        XCTAssertGreaterThan(prediction.x, 20)
        XCTAssertGreaterThan(prediction.y, 10)
    }

    func testPredictionIgnoresTremorAccelerationAndJerk() {
        let sample = MotionSample(
            timestamp: 1,
            position: CGPoint(x: 400, y: 300),
            velocity: CGVector(dx: 100, dy: 0),
            acceleration: CGVector(dx: 4_000, dy: -4_000),
            jerk: CGVector(dx: -160_000, dy: 160_000)
        )

        let prediction = PredictionEngine(horizon: 0.18).predict(from: sample)

        XCTAssertEqual(prediction.x, 418, accuracy: 0.001)
        XCTAssertEqual(prediction.y, 300, accuracy: 0.001)
    }

    func testRearmGateBlocksRepeatClicksUntilPointerMoves() {
        var gate = ActivationRearmGate()
        XCTAssertTrue(gate.allowsActivation(at: .zero, movingAtLeast: 20))

        gate.hold(at: CGPoint(x: 100, y: 100))
        XCTAssertFalse(gate.allowsActivation(at: CGPoint(x: 110, y: 105), movingAtLeast: 20))
        XCTAssertTrue(gate.isWaitingForMovement)

        XCTAssertTrue(gate.allowsActivation(at: CGPoint(x: 130, y: 100), movingAtLeast: 20))
        XCTAssertFalse(gate.isWaitingForMovement)
        XCTAssertTrue(gate.allowsActivation(at: CGPoint(x: 100, y: 100), movingAtLeast: 20))
    }

    func testAssistanceTuningScalesWithMobilityAndJerk() {
        let powerUser = AssistanceTuning.tuned(mobility: .m0, jerk: .j0)
        let highSupport = AssistanceTuning.tuned(mobility: .m3, jerk: .j3)

        XCTAssertGreaterThan(highSupport.deadZoneRadius, powerUser.deadZoneRadius)
        XCTAssertGreaterThan(highSupport.controlRadius, powerUser.controlRadius)
        XCTAssertGreaterThan(highSupport.arcAngleRadians, powerUser.arcAngleRadians)
        XCTAssertLessThan(highSupport.maximumTargets, powerUser.maximumTargets)
        XCTAssertLessThan(highSupport.intentSmoothingAlpha, powerUser.intentSmoothingAlpha)
        XCTAssertGreaterThan(highSupport.autoClickDelay, powerUser.autoClickDelay)
        XCTAssertGreaterThan(highSupport.rearmDistance, powerUser.rearmDistance)
    }

    func testScreenCoordinateSpaceConvertsBetweenAXAndQuartzCoordinates() {
        let topLeftFrame = CGRect(x: 100, y: 50, width: 80, height: 30)
        let appKitFrame = ScreenCoordinateSpace.appKitFrame(fromTopLeftFrame: topLeftFrame, screenMaxY: 1_000)

        XCTAssertEqual(appKitFrame.minX, 100, accuracy: 0.001)
        XCTAssertEqual(appKitFrame.minY, 920, accuracy: 0.001)
        XCTAssertEqual(appKitFrame.width, 80, accuracy: 0.001)
        XCTAssertEqual(appKitFrame.height, 30, accuracy: 0.001)

        let quartzPoint = ScreenCoordinateSpace.quartzPoint(fromAppKitPoint: CGPoint(x: appKitFrame.midX, y: appKitFrame.midY), screenMaxY: 1_000)

        XCTAssertEqual(quartzPoint.x, 140, accuracy: 0.001)
        XCTAssertEqual(quartzPoint.y, 65, accuracy: 0.001)
    }
}

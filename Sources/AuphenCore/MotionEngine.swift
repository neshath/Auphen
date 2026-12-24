import Foundation
import CoreGraphics

public struct VelocityAnalyzer {
    public init() {}

    public func velocity(from previous: MotionSample, to current: MotionSample) -> CGVector {
        let dt = max(current.timestamp - previous.timestamp, .leastNonzeroMagnitude)
        return CGVector(
            dx: (current.position.x - previous.position.x) / dt,
            dy: (current.position.y - previous.position.y) / dt
        )
    }
}

public struct AccelerationAnalyzer {
    public init() {}

    public func acceleration(from previousVelocity: CGVector, to currentVelocity: CGVector, dt: TimeInterval) -> CGVector {
        let delta = max(dt, .leastNonzeroMagnitude)
        return CGVector(
            dx: (currentVelocity.dx - previousVelocity.dx) / delta,
            dy: (currentVelocity.dy - previousVelocity.dy) / delta
        )
    }
}

public struct JerkAnalyzer {
    public init() {}

    public func jerk(from previousAcceleration: CGVector, to currentAcceleration: CGVector, dt: TimeInterval) -> CGVector {
        let delta = max(dt, .leastNonzeroMagnitude)
        return CGVector(
            dx: (currentAcceleration.dx - previousAcceleration.dx) / delta,
            dy: (currentAcceleration.dy - previousAcceleration.dy) / delta
        )
    }
}

public struct MotionSnapshot: Sendable {
    public let sample: MotionSample
    public let speed: Double
    public let accelerationMagnitude: Double
    public let jerkMagnitude: Double
    public let stability: Double
}

public final class MotionEngine {
    public private(set) var history: [MotionSample] = []
    private let velocityAnalyzer = VelocityAnalyzer()
    private let accelerationAnalyzer = AccelerationAnalyzer()
    private let jerkAnalyzer = JerkAnalyzer()

    public init() {}

    public func process(position: CGPoint, timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) -> MotionSnapshot {
        let previous = history.last
        let previousVelocity = previous?.velocity ?? .zero
        let previousAcceleration = previous?.acceleration ?? .zero

        var velocity = CGVector.zero
        var acceleration = CGVector.zero
        var jerk = CGVector.zero

        if let previous {
            velocity = velocityAnalyzer.velocity(
                from: previous,
                to: MotionSample(timestamp: timestamp, position: position)
            )
            acceleration = accelerationAnalyzer.acceleration(
                from: previousVelocity,
                to: velocity,
                dt: max(timestamp - previous.timestamp, .leastNonzeroMagnitude)
            )
            jerk = jerkAnalyzer.jerk(
                from: previousAcceleration,
                to: acceleration,
                dt: max(timestamp - previous.timestamp, .leastNonzeroMagnitude)
            )
        }

        let sample = MotionSample(
            timestamp: timestamp,
            position: position,
            velocity: velocity,
            acceleration: acceleration,
            jerk: jerk
        )

        history.append(sample)
        if history.count > 120 {
            history.removeFirst(history.count - 120)
        }

        return MotionSnapshot(
            sample: sample,
            speed: hypot(velocity.dx, velocity.dy),
            accelerationMagnitude: hypot(acceleration.dx, acceleration.dy),
            jerkMagnitude: hypot(jerk.dx, jerk.dy),
            stability: stabilityScore(for: sample)
        )
    }

    public func reset() {
        history.removeAll(keepingCapacity: true)
    }

    public func stabilityScore(for sample: MotionSample) -> Double {
        let speed = hypot(sample.velocity.dx, sample.velocity.dy)
        let acceleration = hypot(sample.acceleration.dx, sample.acceleration.dy)
        let jerk = hypot(sample.jerk.dx, sample.jerk.dy)
        let raw = 1.0 / (1.0 + (speed / 900.0) + (acceleration / 5000.0) + (jerk / 45000.0))
        return min(max(raw, 0), 1)
    }
}

public struct PredictionEngine {
    public var horizon: TimeInterval = 0.18

    public init(horizon: TimeInterval = 0.18) {
        self.horizon = horizon
    }

    public func predict(from sample: MotionSample) -> CGPoint {
        // Velocity only. A few pixels of tremor produce huge acceleration and jerk values, which
        // threw the prediction hundreds of points away and kept switching the selected target.
        return CGPoint(
            x: sample.position.x + sample.velocity.dx * horizon,
            y: sample.position.y + sample.velocity.dy * horizon
        )
    }
}

/// Blocks auto-click after an activation until the pointer has clearly moved, so resting on a
/// target does not click it again and again.
public struct ActivationRearmGate: Sendable {
    private var anchor: CGPoint?

    public init() {}

    public var isWaitingForMovement: Bool { anchor != nil }

    public mutating func hold(at point: CGPoint) {
        anchor = point
    }

    public mutating func release() {
        anchor = nil
    }

    public mutating func allowsActivation(at point: CGPoint, movingAtLeast distance: CGFloat) -> Bool {
        guard let anchor else { return true }
        guard hypot(point.x - anchor.x, point.y - anchor.y) >= distance else { return false }
        self.anchor = nil
        return true
    }
}

public struct ConfidenceEngine {
    public init() {}

    public func confidence(stability: Double, distance: Double, roleBoost: Double, historyBoost: Double) -> Double {
        let distanceScore = 1.0 / (1.0 + max(distance, 0) / 250.0)
        let blended = (0.45 * stability) + (0.30 * distanceScore) + (0.15 * roleBoost) + (0.10 * historyBoost)
        return min(max(blended, 0), 1)
    }
}

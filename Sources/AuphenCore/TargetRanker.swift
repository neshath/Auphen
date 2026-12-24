import Foundation
import CoreGraphics

public struct TargetRanker {
    private let predictionEngine: PredictionEngine
    private let confidenceEngine: ConfidenceEngine

    public init(predictionEngine: PredictionEngine = PredictionEngine(), confidenceEngine: ConfidenceEngine = ConfidenceEngine()) {
        self.predictionEngine = predictionEngine
        self.confidenceEngine = confidenceEngine
    }

    public func rank(targets: [AXTarget], context: RankingContext, sample: MotionSample) -> [RankedTarget] {
        let predictedCursor = predictionEngine.predict(from: sample)
        let stable = hypot(sample.velocity.dx, sample.velocity.dy) < 120
        let historyBoostByID = Dictionary(uniqueKeysWithValues: context.recentActivations.enumerated().map { index, id in
            (id, max(0, 1.0 - Double(index) * 0.15))
        })

        let ranked = targets.compactMap { target -> RankedTarget? in
            guard target.snapshot.enabled, target.snapshot.isVisible else { return nil }
            if context.ignoredRoles.contains(target.snapshot.role) {
                return nil
            }

            let center = CGPoint(
                x: target.snapshot.frame.midX,
                y: target.snapshot.frame.midY
            )
            let distance = predictedCursor.distance(to: center)
            guard distance <= context.activationRadius * 2.0 else { return nil }

            let directionScore = directionalityScore(
                from: context.cursorPosition,
                velocity: context.velocity,
                to: center
            )
            let sizeScore = geometryScore(for: target.snapshot.frame)
            let roleBoost = roleWeight(for: target.snapshot.role, preferredRoles: context.preferredRoles)
            let sourceBoost = sourceWeight(for: target.snapshot.source, confidence: target.snapshot.confidence)
            let historyBoost = historyBoostByID[target.id] ?? 0
            let confidence = confidenceEngine.confidence(
                stability: stable ? 0.95 : 0.65,
                distance: distance,
                roleBoost: roleBoost * sourceBoost,
                historyBoost: historyBoost
            )

            let proximityScore = max(0, 1.0 - (distance / max(context.activationRadius, 1)))
            let score = (0.40 * proximityScore) + (0.18 * directionScore) + (0.16 * roleBoost) + (0.10 * sizeScore) + (0.10 * confidence) + (0.06 * sourceBoost)
            return RankedTarget(
                targetID: target.id,
                score: score,
                confidence: confidence,
                distance: distance,
                predictedPoint: predictedCursor
            )
        }

        return ranked.sorted { lhs, rhs in
            if lhs.score == rhs.score {
                return lhs.distance < rhs.distance
            }
            return lhs.score > rhs.score
        }
    }

    private func directionalityScore(from origin: CGPoint, velocity: CGVector, to destination: CGPoint) -> Double {
        let travel = CGPoint(x: destination.x - origin.x, y: destination.y - origin.y)
        let travelLength = max(hypot(travel.x, travel.y), .leastNonzeroMagnitude)
        let velocityVector = CGPoint(x: velocity.dx, y: velocity.dy)
        let velocityLength = max(hypot(velocityVector.x, velocityVector.y), .leastNonzeroMagnitude)
        let dot = (travel.x * velocityVector.x) + (travel.y * velocityVector.y)
        let normalized = dot / (travelLength * velocityLength)
        return min(max((normalized + 1.0) / 2.0, 0), 1)
    }

    private func roleWeight(for role: String, preferredRoles: [String]) -> Double {
        if preferredRoles.contains(role) { return 1.0 }

        switch role {
        case "AXButton", "AXToolbarButton", "AXMenuItem", "AXLink", "AXTextField", "AXSearchField":
            return 0.95
        case "AXCheckbox", "AXRadioButton", "AXPopUpButton", "AXComboBox", "AXSegmentedControl":
            return 0.82
        case "AXCell", "AXRow":
            return 0.58
        case "AXImage", "AXStaticText":
            return 0.46
        case "AXTable", "AXOutline", "AXBrowser":
            return 0.36
        case "AXWebArea":
            return 0.22
        default:
            return 0.30
        }
    }

    private func geometryScore(for frame: CGRect) -> Double {
        let area = frame.width * frame.height
        guard area > 0 else { return 0 }

        let idealArea: CGFloat = 8_000
        let areaRatio = min(area, idealArea) / max(area, idealArea)
        let aspectRatio = max(frame.width / max(frame.height, 1), frame.height / max(frame.width, 1))
        let aspectPenalty = min(max((aspectRatio - 1.0) / 12.0, 0), 0.45)
        let giantPenalty: Double = area > 180_000 ? 0.45 : 0

        return max(0.05, Double(areaRatio) - Double(aspectPenalty) - giantPenalty)
    }

    private func sourceWeight(for source: TargetSource, confidence: Double) -> Double {
        switch source {
        case .accessibility:
            return 1.0
        case .learned:
            return 0.88 * confidence
        case .visual:
            return 0.74 * confidence
        case .predicted:
            return 0.58 * confidence
        case .fallback:
            return 0.42 * confidence
        }
    }
}

/// Picks the target the pointer is resting on or right beside. Choosing by angle alone selects a
/// different control when several sit in the same direction, as in a crowded toolbar.
public struct PointerSnapSelector: Sendable {
    public var captureDistance: CGFloat
    public var switchMargin: CGFloat

    private static let containerRoles: Set<String> = ["AXGroup", "AXWebArea", "AXTable", "AXOutline", "AXBrowser"]

    public init(captureDistance: CGFloat = 24, switchMargin: CGFloat = 14) {
        self.captureDistance = captureDistance
        self.switchMargin = switchMargin
    }

    public func select(
        from targets: [AXTarget],
        pointer: CGPoint,
        currentTargetID: String?,
        ignoredRoles: [String] = []
    ) -> AXTarget? {
        var best: (target: AXTarget, distance: CGFloat, area: CGFloat)?
        var current: (target: AXTarget, distance: CGFloat)?

        for target in targets {
            let snapshot = target.snapshot
            guard snapshot.enabled, snapshot.isVisible else { continue }
            guard !Self.containerRoles.contains(snapshot.role), !ignoredRoles.contains(snapshot.role) else { continue }

            let distance = edgeDistance(from: pointer, to: snapshot.frame)
            guard distance <= captureDistance else { continue }

            if target.id == currentTargetID {
                current = (target, distance)
            }

            // On a tie, such as a link inside a row, prefer the smaller and more specific target.
            let area = snapshot.frame.width * snapshot.frame.height
            if let known = best {
                guard distance < known.distance || (distance == known.distance && area < known.area) else { continue }
            }
            best = (target, distance, area)
        }

        guard let best else { return nil }
        guard let current, current.target.id != best.target.id else { return best.target }

        // Keep the current target unless the new one is clearly closer, so a small shake near a
        // border does not switch. A target nested inside the current one may always take over.
        let frame = best.target.snapshot.frame
        let isNested = current.target.snapshot.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
        if !isNested, current.distance - best.distance < switchMargin {
            return current.target
        }
        return best.target
    }

    private func edgeDistance(from point: CGPoint, to frame: CGRect) -> CGFloat {
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return hypot(dx, dy)
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> Double {
        Double(hypot(other.x - x, other.y - y))
    }
}

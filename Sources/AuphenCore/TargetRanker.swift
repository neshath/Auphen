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

private extension CGPoint {
    func distance(to other: CGPoint) -> Double {
        Double(hypot(other.x - x, other.y - y))
    }
}

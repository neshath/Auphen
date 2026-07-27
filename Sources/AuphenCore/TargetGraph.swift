import Foundation
import CoreGraphics

public enum TargetGraph {
    public static func merge(accessibilityTargets: [AXTarget], predictedTargets: [AXTarget]) -> [AXTarget] {
        merge(accessibilityTargets: accessibilityTargets, predictedTargets: predictedTargets, visualTargets: [])
    }

    public static func merge(accessibilityTargets: [AXTarget], predictedTargets: [AXTarget], visualTargets: [AXTarget]) -> [AXTarget] {
        return merge(accessibilityTargets: accessibilityTargets, nonAccessibilityTargets: predictedTargets + visualTargets)
    }

    private static func merge(accessibilityTargets: [AXTarget], nonAccessibilityTargets: [AXTarget]) -> [AXTarget] {
        guard !nonAccessibilityTargets.isEmpty else { return accessibilityTargets }
        guard !accessibilityTargets.isEmpty else { return nonAccessibilityTargets }

        let filteredNonAccessibilityTargets = nonAccessibilityTargets.filter { predicted in
            !accessibilityTargets.contains { real in
                isDuplicate(predicted: predicted.snapshot, real: real.snapshot)
            }
        }

        return accessibilityTargets + filteredNonAccessibilityTargets
    }

    private static func isDuplicate(predicted: AXTargetSnapshot, real: AXTargetSnapshot) -> Bool {
        let predictedCenter = CGPoint(x: predicted.frame.midX, y: predicted.frame.midY)
        let realCenter = CGPoint(x: real.frame.midX, y: real.frame.midY)
        if predictedCenter.distance(to: realCenter) < 34 {
            return true
        }

        guard
            let predictedTitle = predicted.title?.lowercased(),
            let realTitle = real.title?.lowercased(),
            !predictedTitle.isEmpty,
            !realTitle.isEmpty
        else {
            return false
        }

        return predictedTitle == realTitle && predicted.frame.intersects(real.frame.insetBy(dx: -24, dy: -24))
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }
}

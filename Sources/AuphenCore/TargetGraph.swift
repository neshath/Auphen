import Foundation
import CoreGraphics

public enum TargetGraph {
    public static func merge(accessibilityTargets: [AXTarget], visualTargets: [AXTarget]) -> [AXTarget] {
        let newVisualTargets = visualTargets.filter { visual in
            !accessibilityTargets.contains { real in
                isDuplicate(visual: visual.snapshot, real: real.snapshot)
            }
        }

        return accessibilityTargets + newVisualTargets
    }

    private static func isDuplicate(visual: AXTargetSnapshot, real: AXTargetSnapshot) -> Bool {
        let visualCenter = CGPoint(x: visual.frame.midX, y: visual.frame.midY)
        let realCenter = CGPoint(x: real.frame.midX, y: real.frame.midY)
        if visualCenter.distance(to: realCenter) < 34 {
            return true
        }

        guard
            let visualTitle = visual.title?.lowercased(),
            let realTitle = real.title?.lowercased(),
            !visualTitle.isEmpty,
            !realTitle.isEmpty
        else {
            return false
        }

        return visualTitle == realTitle && visual.frame.intersects(real.frame.insetBy(dx: -24, dy: -24))
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }
}

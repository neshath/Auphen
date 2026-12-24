import Foundation
import CoreGraphics
import AppKit

public enum TargetSource: String, Codable, Hashable, Sendable {
    case accessibility
    case visual
    case predicted
    case learned
    case fallback
}

public struct AXTargetSnapshot: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let frame: CGRect
    public let role: String
    public let title: String?
    public let identifier: String?
    public let enabled: Bool
    public let isVisible: Bool
    public let lastSeen: Date
    public let source: TargetSource
    public let confidence: Double

    public init(
        id: String = UUID().uuidString,
        pid: pid_t,
        bundleIdentifier: String?,
        frame: CGRect,
        role: String,
        title: String?,
        identifier: String?,
        enabled: Bool,
        isVisible: Bool = true,
        lastSeen: Date = Date(),
        source: TargetSource = .accessibility,
        confidence: Double = 1.0
    ) {
        self.id = id
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.frame = frame
        self.role = role
        self.title = title
        self.identifier = identifier
        self.enabled = enabled
        self.isVisible = isVisible
        self.lastSeen = lastSeen
        self.source = source
        self.confidence = confidence
    }
}

public final class AXTarget: Identifiable, @unchecked Sendable {
    public let snapshot: AXTargetSnapshot
    public let element: AXUIElement?

    public var id: String { snapshot.id }

    public init(snapshot: AXTargetSnapshot, element: AXUIElement?) {
        self.snapshot = snapshot
        self.element = element
    }
}

public struct MotionSample: Codable, Hashable, Sendable {
    public let timestamp: TimeInterval
    public let position: CGPoint
    public let velocity: CGVector
    public let acceleration: CGVector
    public let jerk: CGVector

    public init(
        timestamp: TimeInterval,
        position: CGPoint,
        velocity: CGVector = .zero,
        acceleration: CGVector = .zero,
        jerk: CGVector = .zero
    ) {
        self.timestamp = timestamp
        self.position = position
        self.velocity = velocity
        self.acceleration = acceleration
        self.jerk = jerk
    }
}

public enum MobilityClass: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case m0
    case m1
    case m2
    case m3

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .m0:
            return "M0 - full hand"
        case .m1:
            return "M1 - one hand"
        case .m2:
            return "M2 - thumb/index or ankle"
        case .m3:
            return "M3 - elbow/shoulder"
        }
    }

    public var detail: String {
        switch self {
        case .m0:
            return "Power users and users with full hand/finger mobility."
        case .m1:
            return "Single-hand use with five-finger control."
        case .m2:
            return "Limited precise control from thumb/index, ankle, or similar input."
        case .m3:
            return "Large-joint input where tiny precise movement is difficult."
        }
    }
}

public enum JerkClass: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case j0
    case j1
    case j2
    case j3

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .j0:
            return "J0 - steady"
        case .j1:
            return "J1 - occasional jitter"
        case .j2:
            return "J2 - frequent jitter"
        case .j3:
            return "J3 - chaotic jitter"
        }
    }

    public var detail: String {
        switch self {
        case .j0:
            return "No meaningful tremor or correction needed."
        case .j1:
            return "Small non-frequent jitter; preserve responsiveness."
        case .j2:
            return "Frequent jitter; smooth intent and reduce visual crowding."
        case .j3:
            return "Unpredictable movement; prioritize stability and confirmation."
        }
    }
}

public struct AssistanceTuning: Hashable, Sendable {
    public var deadZoneRadius: CGFloat
    public var controlRadius: CGFloat
    public var arcAngleRadians: CGFloat
    public var maximumTargets: Int
    public var latchDelay: TimeInterval
    public var autoClickDelay: TimeInterval
    public var intentSmoothingAlpha: CGFloat
    public var rearmDistance: CGFloat
    public var pathWidthMultiplier: CGFloat
    public var animationSpeedMultiplier: Double

    public init(
        deadZoneRadius: CGFloat,
        controlRadius: CGFloat,
        arcAngleRadians: CGFloat,
        maximumTargets: Int,
        latchDelay: TimeInterval,
        autoClickDelay: TimeInterval,
        intentSmoothingAlpha: CGFloat,
        rearmDistance: CGFloat,
        pathWidthMultiplier: CGFloat,
        animationSpeedMultiplier: Double
    ) {
        self.deadZoneRadius = deadZoneRadius
        self.controlRadius = controlRadius
        self.arcAngleRadians = arcAngleRadians
        self.maximumTargets = maximumTargets
        self.latchDelay = latchDelay
        self.autoClickDelay = autoClickDelay
        self.intentSmoothingAlpha = intentSmoothingAlpha
        self.rearmDistance = rearmDistance
        self.pathWidthMultiplier = pathWidthMultiplier
        self.animationSpeedMultiplier = animationSpeedMultiplier
    }

    public static func tuned(mobility: MobilityClass, jerk: JerkClass) -> AssistanceTuning {
        let mobilityIndex = CGFloat(MobilityClass.allCases.firstIndex(of: mobility) ?? 0)
        let jerkIndex = CGFloat(JerkClass.allCases.firstIndex(of: jerk) ?? 0)

        let baseDeadZone: CGFloat
        let baseControlRadius: CGFloat
        let baseArcDegrees: CGFloat
        let baseMaximumTargets: Int
        let baseLatchDelay: TimeInterval
        let baseAutoClickDelay: TimeInterval

        switch mobility {
        case .m0:
            baseDeadZone = 3
            baseControlRadius = 96
            baseArcDegrees = 90
            baseMaximumTargets = 36
            baseLatchDelay = 0.75
            baseAutoClickDelay = 1.15
        case .m1:
            baseDeadZone = 4
            baseControlRadius = 112
            baseArcDegrees = 105
            baseMaximumTargets = 30
            baseLatchDelay = 0.90
            baseAutoClickDelay = 1.35
        case .m2:
            baseDeadZone = 6
            baseControlRadius = 136
            baseArcDegrees = 125
            baseMaximumTargets = 22
            baseLatchDelay = 1.05
            baseAutoClickDelay = 1.65
        case .m3:
            baseDeadZone = 9
            baseControlRadius = 164
            baseArcDegrees = 150
            baseMaximumTargets = 14
            baseLatchDelay = 1.25
            baseAutoClickDelay = 2.00
        }

        let smoothingAlpha: CGFloat
        switch jerk {
        case .j0:
            smoothingAlpha = 1.0
        case .j1:
            smoothingAlpha = 0.64
        case .j2:
            smoothingAlpha = 0.40
        case .j3:
            smoothingAlpha = 0.24
        }

        let targetReduction = Int(jerkIndex * 3)
        let arcDegrees = min(178, baseArcDegrees + jerkIndex * 10)
        return AssistanceTuning(
            deadZoneRadius: baseDeadZone + jerkIndex * 1.5,
            controlRadius: baseControlRadius + jerkIndex * 10,
            arcAngleRadians: arcDegrees * .pi / 180,
            maximumTargets: max(8, baseMaximumTargets - targetReduction),
            latchDelay: baseLatchDelay + TimeInterval(jerkIndex) * 0.18,
            autoClickDelay: baseAutoClickDelay + TimeInterval(jerkIndex) * 0.28,
            intentSmoothingAlpha: smoothingAlpha,
            rearmDistance: 12 + jerkIndex * 7,
            pathWidthMultiplier: 1.0 + mobilityIndex * 0.08 + jerkIndex * 0.10,
            animationSpeedMultiplier: max(0.42, 1.0 - Double(jerkIndex) * 0.14)
        )
    }
}

public struct AppProfile: Codable, Hashable, Sendable {
    public var bundleIdentifier: String
    public var activationRadius: CGFloat
    public var preferredRoles: [String]
    public var ignoredRoles: [String]
    public var pathColor: RGBAColor
    public var pathWidth: CGFloat
    public var maximumTargets: Int
    public var showLabels: Bool
    public var animationSpeed: Double

    public init(
        bundleIdentifier: String,
        activationRadius: CGFloat,
        preferredRoles: [String],
        ignoredRoles: [String],
        pathColor: RGBAColor,
        pathWidth: CGFloat,
        maximumTargets: Int,
        showLabels: Bool,
        animationSpeed: Double
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.activationRadius = activationRadius
        self.preferredRoles = preferredRoles
        self.ignoredRoles = ignoredRoles
        self.pathColor = pathColor
        self.pathWidth = pathWidth
        self.maximumTargets = maximumTargets
        self.showLabels = showLabels
        self.animationSpeed = animationSpeed
    }

    public static let `default` = AppProfile(
        bundleIdentifier: "Default",
        activationRadius: 220,
        preferredRoles: ["AXButton", "AXToolbarButton", "AXMenuItem"],
        ignoredRoles: ["AXGroup"],
        pathColor: RGBAColor(red: 0.12, green: 0.72, blue: 0.95, alpha: 1.0),
        pathWidth: 2.6,
        maximumTargets: 24,
        showLabels: true,
        animationSpeed: 1.0
    )
}

public struct RGBAColor: Codable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let accent = RGBAColor(red: 0.12, green: 0.72, blue: 0.95, alpha: 1.0)
}

public struct RankingContext: Sendable {
    public var cursorPosition: CGPoint
    public var velocity: CGVector
    public var acceleration: CGVector
    public var jerk: CGVector
    public var recentActivations: [String]
    public var preferredRoles: [String]
    public var ignoredRoles: [String]
    public var activationRadius: CGFloat

    public init(
        cursorPosition: CGPoint,
        velocity: CGVector = .zero,
        acceleration: CGVector = .zero,
        jerk: CGVector = .zero,
        recentActivations: [String] = [],
        preferredRoles: [String] = [],
        ignoredRoles: [String] = [],
        activationRadius: CGFloat = 220
    ) {
        self.cursorPosition = cursorPosition
        self.velocity = velocity
        self.acceleration = acceleration
        self.jerk = jerk
        self.recentActivations = recentActivations
        self.preferredRoles = preferredRoles
        self.ignoredRoles = ignoredRoles
        self.activationRadius = activationRadius
    }
}

public struct RankedTarget: Identifiable, Hashable, Sendable {
    public let id: String
    public let targetID: String
    public let score: Double
    public let confidence: Double
    public let distance: Double
    public let predictedPoint: CGPoint

    public init(
        targetID: String,
        score: Double,
        confidence: Double,
        distance: Double,
        predictedPoint: CGPoint
    ) {
        self.id = targetID
        self.targetID = targetID
        self.score = score
        self.confidence = confidence
        self.distance = distance
        self.predictedPoint = predictedPoint
    }
}

public struct InteractionTiming: Hashable, Sendable {
    public var targetTitle: String?
    public var latchElapsed: TimeInterval
    public var latchDuration: TimeInterval
    public var clickElapsed: TimeInterval
    public var clickDuration: TimeInterval
    public var isLatched: Bool
    public var isClicking: Bool
    public var statusText: String?
    /// Tells the person what to do next, in place of the auto-click timer.
    public var prompt: String?

    public init(
        targetTitle: String? = nil,
        latchElapsed: TimeInterval = 0,
        latchDuration: TimeInterval = 1,
        clickElapsed: TimeInterval = 0,
        clickDuration: TimeInterval = 1.5,
        isLatched: Bool = false,
        isClicking: Bool = false,
        statusText: String? = nil
    ) {
        self.targetTitle = targetTitle
        self.latchElapsed = latchElapsed
        self.latchDuration = latchDuration
        self.clickElapsed = clickElapsed
        self.clickDuration = clickDuration
        self.isLatched = isLatched
        self.isClicking = isClicking
        self.statusText = statusText
    }

    public static let idle = InteractionTiming()

    public var latchProgress: Double {
        guard latchDuration > 0 else { return 1 }
        return min(1, max(0, latchElapsed / latchDuration))
    }

    public var clickProgress: Double {
        guard clickDuration > 0 else { return 1 }
        return min(1, max(0, clickElapsed / clickDuration))
    }

    public var latchRemaining: TimeInterval {
        max(0, latchDuration - latchElapsed)
    }

    public var clickRemaining: TimeInterval {
        max(0, clickDuration - clickElapsed)
    }
}

public enum ScreenCoordinateSpace {
    public static func appKitFrame(fromTopLeftFrame frame: CGRect, screenMaxY: CGFloat) -> CGRect {
        CGRect(
            x: frame.minX,
            y: screenMaxY - frame.minY - frame.height,
            width: frame.width,
            height: frame.height
        )
    }

    public static func quartzPoint(fromAppKitPoint point: CGPoint, screenMaxY: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: screenMaxY - point.y)
    }
}

public struct UsageSummary: Codable, Hashable, Sendable {
    public var sessionStartedAt: Date
    public var sessionEndedAt: Date?
    public var distanceTravelled: Double
    public var activations: Int
    public var targetsActivated: Int
    public var averageVelocity: Double
    public var averageJerk: Double

    public init(
        sessionStartedAt: Date = Date(),
        sessionEndedAt: Date? = nil,
        distanceTravelled: Double = 0,
        activations: Int = 0,
        targetsActivated: Int = 0,
        averageVelocity: Double = 0,
        averageJerk: Double = 0
    ) {
        self.sessionStartedAt = sessionStartedAt
        self.sessionEndedAt = sessionEndedAt
        self.distanceTravelled = distanceTravelled
        self.activations = activations
        self.targetsActivated = targetsActivated
        self.averageVelocity = averageVelocity
        self.averageJerk = averageJerk
    }
}

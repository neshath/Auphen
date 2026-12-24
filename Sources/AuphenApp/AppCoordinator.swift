import Foundation
import AppKit
import CoreGraphics
import AuphenCore

@MainActor
final class AppCoordinator: ObservableObject {
    let profileStore: ProfileStore
    let metricsStore: MetricsStore
    let accessibilityService: AccessibilityService
    let targetCache: AccessibilityTargetCache
    let layoutScanner: LayoutMappingScanner
    let visionScanner: VisionTargetScanner
    let motionEngine: MotionEngine
    let targetRanker: TargetRanker
    let actionEngine: ActionEngine
    let renderingEngine: RenderingEngine
    let overlayController: OverlayWindowController
    let settingsStore: SettingsStore
    let settingsViewModel: SettingsViewModel

    @Published private(set) var isOverlayVisible: Bool = false
    @Published private(set) var rankedTargets: [RankedTarget] = []
    @Published private(set) var targetsByID: [String: AXTarget] = [:]
    @Published private(set) var currentProfile: AppProfile = .default
    @Published private(set) var isDebugOverlayVisible: Bool = false

    private var motionTimer: DispatchSourceTimer?
    private var lastPredictedTargetCount: Int = 0
    private var lastVisualTargetCount: Int = 0
    private var lastVisionTargets: [AXTarget] = []
    private var lastVisionScanAt: Date = .distantPast
    private var lastTargetRefreshAt: Date = .distantPast
    private var lastRenderedAt: Date = .distantPast
    private var cachedTargets: [AXTarget] = []
    private var cachedScannedTargetCount: Int = 0
    private var overlayOrigin: CGPoint?
    private var isPerformingActivation = false
    private var globalMouseDownMonitor: Any?
    private var dwellTargetID: String?
    private var latchedTargetID: String?
    private var dwellStartedAt: Date?
    private var autoClickedTargetID: String?
    private var pointedTargetID: String?
    private var rearmGate = ActivationRearmGate()
    private var confirmationGate = ActionConfirmationGate()
    private var tremorEstimator = TremorEstimator()
    private var recentActivationKeys: [String] = []
    private let pointerSnapSelector = PointerSnapSelector()
    private var stabilizedIntentPoint: CGPoint?
    private var interactionTiming: InteractionTiming = .idle
    private var dwellCooldownUntil: Date = .distantPast

    init() {
        self.profileStore = ProfileStore()
        self.metricsStore = MetricsStore()
        self.accessibilityService = AccessibilityService()
        self.targetCache = AccessibilityTargetCache(scanner: accessibilityService)
        self.targetCache.refreshInterval = 1.0
        self.layoutScanner = LayoutMappingScanner()
        self.visionScanner = VisionTargetScanner()
        self.motionEngine = MotionEngine()
        self.targetRanker = TargetRanker()
        self.actionEngine = ActionEngine()
        self.renderingEngine = RenderingEngine()
        self.overlayController = OverlayWindowController(renderingEngine: renderingEngine)
        self.settingsStore = SettingsStore()
        self.settingsViewModel = SettingsViewModel(store: settingsStore, profileStore: profileStore, metricsStore: metricsStore)
        self.overlayController.onActivationClick = { [weak self] point in
            self?.activateTargetForOverlayClick(at: point)
        }
        self.overlayController.onCancel = { [weak self] in
            self?.hideOverlay()
        }
        self.overlayController.onOpenSettings = { [weak self] in
            self?.openSettingsFromOverlay()
        }
        self.overlayController.onRecenter = { [weak self] in
            self?.recenterOverlay()
        }
    }

    func bootstrap() {
        metricsStore.beginSession()
        if !accessibilityService.isTrusted {
            accessibilityService.requestTrustPrompt()
        }
        refreshProfile()
        startMotionTracking()
    }

    func requestAccessibilityPermission() {
        accessibilityService.requestTrustPrompt()
    }

    func requestScreenRecordingPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    var permissionSummary: String {
        let accessibility = accessibilityService.isTrusted ? "Accessibility ready" : "Accessibility needed"
        let screen = CGPreflightScreenCaptureAccess() ? "Vision ready" : "Vision needs Screen Recording"
        return "\(accessibility) - \(screen)"
    }

    func toggleDebugOverlay() {
        isDebugOverlayVisible.toggle()
        refreshAndRender()
    }

    func recenterOverlay() {
        guard isOverlayVisible else { return }
        overlayOrigin = currentOverlayCenter()
        pointedTargetID = nil
        rearmGate.release()
        stabilizedIntentPoint = nil
        resetDwellAutomation(statusText: "Recentered")
        refreshAndRender()
    }

    func refreshProfile() {
        currentProfile = profileStore.profile(for: activeProfileIdentifier())
        settingsViewModel.synchronizeFromStore()
    }

    func toggleOverlay() {
        isOverlayVisible ? hideOverlay() : showOverlay()
    }

    func showOverlay() {
        guard !isOverlayVisible else { return }
        if !accessibilityService.isTrusted {
            accessibilityService.requestTrustPrompt()
        }
        overlayOrigin = currentOverlayCenter()
        lastVisionScanAt = .distantPast
        lastTargetRefreshAt = .distantPast
        lastRenderedAt = .distantPast
        lastVisionTargets = []
        cachedTargets = []
        cachedScannedTargetCount = 0
        pointedTargetID = nil
        // Wait for the first deliberate movement, so opening the overlay never clicks by itself.
        rearmGate.hold(at: NSEvent.mouseLocation)
        confirmationGate.reset()
        stabilizedIntentPoint = nil
        resetDwellAutomation()
        isOverlayVisible = true
        startOverlayClickMonitoring()
        overlayController.show(at: NSEvent.mouseLocation)
        refreshAndRender()
    }

    func hideOverlay() {
        guard isOverlayVisible else { return }
        isPerformingActivation = false
        isOverlayVisible = false
        overlayOrigin = nil
        lastVisionTargets = []
        lastVisualTargetCount = 0
        cachedTargets = []
        cachedScannedTargetCount = 0
        pointedTargetID = nil
        rearmGate.release()
        stabilizedIntentPoint = nil
        resetDwellAutomation()
        stopOverlayClickMonitoring()
        overlayController.hide()
    }

    func confirmHighestRankedTarget() {
        guard let best = rankedTargets.first, let target = targetsByID[best.targetID] else { return }
        activate(target: target)
    }

    private func openSettingsFromOverlay() {
        settingsViewModel.openSettingsWindow()
        resetDwellAutomation(statusText: "Settings")
        refreshAndRender()
    }

    /// The kind and title of a target. Unlike its id, this stays the same between scans.
    private func stableKey(for target: AXTarget) -> String {
        "\(target.snapshot.role)|\(displayName(for: target.snapshot))"
    }

    private func requestActivation(of target: AXTarget) {
        guard !isPerformingActivation else { return }
        if settingsStore.confirmsRiskyActions,
           !confirmationGate.shouldActivate(key: stableKey(for: target), title: target.snapshot.title, at: ProcessInfo.processInfo.systemUptime) {
            resetDwellAutomation(statusText: "Confirm")
            rearmGate.hold(at: stabilizedIntentPoint ?? NSEvent.mouseLocation)
            return
        }
        activate(target: target)
    }

    private func currentTuning() -> AssistanceTuning {
        let jerk = settingsStore.adaptsToTremor
            ? JerkClass.stronger(settingsStore.jerkClass, tremorEstimator.jerkClass)
            : settingsStore.jerkClass
        return AssistanceTuning.tuned(mobility: settingsStore.mobilityClass, jerk: jerk)
    }

    private func activate(target: AXTarget) {
        guard !isPerformingActivation else { return }
        isPerformingActivation = true
        overlayController.setHitTestingEnabled(false)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            var activationSucceeded = false
            do {
                try self.actionEngine.activate(target: target)
                self.metricsStore.recordActivation(targetActivated: true)
                activationSucceeded = true
            } catch {
                self.metricsStore.recordActivation(targetActivated: false)
            }
            self.markTargetActivated(target, statusText: activationSucceeded ? "Clicked" : "Click blocked")
            self.dwellCooldownUntil = Date().addingTimeInterval(0.55)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self else { return }
                self.isPerformingActivation = false
                if self.isOverlayVisible {
                    self.overlayController.ensureVisible()
                    self.refreshAndRender()
                }
            }
            if self.isOverlayVisible {
                self.lastTargetRefreshAt = .distantPast
                self.refreshAndRender()
            }
        }
    }

    private func startMotionTracking() {
        motionTimer?.cancel()
        motionTimer = DispatchSource.makeTimerSource(queue: .main)
        motionTimer?.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(8))
        motionTimer?.setEventHandler { [weak self] in
            self?.refreshAndRender()
        }
        motionTimer?.resume()
    }

    private func refreshAndRender() {
        guard isOverlayVisible else { return }

        let now = Date()
        guard now.timeIntervalSince(lastRenderedAt) >= 0.030 else { return }
        lastRenderedAt = now
        let cursor = NSEvent.mouseLocation
        let origin = overlayOrigin ?? currentOverlayCenter()
        let snapshot = motionEngine.process(position: cursor)
        tremorEstimator.process(position: cursor, timestamp: snapshot.sample.timestamp)
        confirmationGate.expire(at: snapshot.sample.timestamp)
        let tuning = currentTuning()
        let isDwellTracking = dwellStartedAt != nil && autoClickedTargetID == nil
        let shouldRefreshTargets = (now.timeIntervalSince(lastTargetRefreshAt) >= 0.16 && !isDwellTracking) || cachedTargets.isEmpty
        if shouldRefreshTargets {
            refreshProfile()
            lastTargetRefreshAt = now
            cachedTargets = refreshTargets(near: cursor)
        }
        let targets = cachedTargets

        targetsByID = Dictionary(targets.map { ($0.id, $0) }, uniquingKeysWith: { lhs, _ in lhs })
        let intentPoint = stabilizedIntentReferencePoint(cursor: cursor, origin: origin, tuning: tuning)
        let intentVector = CGVector(dx: intentPoint.x - origin.x, dy: intentPoint.y - origin.y)
        let rankingRadius = screenDistanceBudget(from: origin)
        let rankingContext = RankingContext(
            cursorPosition: origin,
            velocity: intentVector,
            acceleration: snapshot.sample.acceleration,
            jerk: snapshot.sample.jerk,
            recentActivations: recentActivationIDs(in: targets),
            preferredRoles: currentProfile.preferredRoles,
            ignoredRoles: currentProfile.ignoredRoles,
            activationRadius: rankingRadius
        )
        let intentTargets = targetsInActiveIntentZone(targets: targets, origin: origin, intentPoint: intentPoint, tuning: tuning)
        let ranked = targetRanker.rank(targets: intentTargets, context: rankingContext, sample: MotionSample(
            timestamp: snapshot.sample.timestamp,
            position: intentPoint,
            velocity: intentVector,
            acceleration: snapshot.sample.acceleration,
            jerk: snapshot.sample.jerk
        ))
        let targetLimit = effectiveTargetLimit(tuning: tuning)
        let candidates = ranked.isEmpty ? nearestVisibleTargets(from: intentTargets, cursor: intentPoint) : ranked
        rankedTargets = angleFollowingTargets(candidates, targetsByID: targetsByID, origin: origin, intentPoint: intentPoint, limit: targetLimit)
        rankedTargets = promotePointedTargetIfNeeded(rankedTargets, targets: targets, origin: origin, intentPoint: intentPoint, tuning: tuning, limit: targetLimit)
        let dwellActivationTarget = updateDwellAutomation(now: now, intentPoint: intentPoint, tuning: tuning)
        rankedTargets = promoteLatchedTargetIfNeeded(rankedTargets)
        var renderProfile = currentProfile
        renderProfile.maximumTargets = targetLimit
        renderProfile.pathWidth = CGFloat(settingsStore.pathWidth) * tuning.pathWidthMultiplier
        renderProfile.animationSpeed = currentProfile.animationSpeed * settingsStore.animationSpeed * tuning.animationSpeedMultiplier

        metricsStore.record(
            distance: Double(snapshot.speed / 120.0),
            velocity: snapshot.speed,
            jerk: snapshot.jerkMagnitude
        )

        overlayController.render(
            cursorPosition: origin,
            rankedTargets: rankedTargets,
            targetsByID: targetsByID,
            profile: renderProfile,
            showLabels: settingsStore.showLabels,
            interactionTiming: interactionTiming,
            debugMessage: isDebugOverlayVisible ? accessibilityDebugMessage(scannedTargets: cachedScannedTargetCount, renderedTargets: rankedTargets.count) : nil
        )

        if let dwellActivationTarget {
            requestActivation(of: dwellActivationTarget)
        }
    }

    private func refreshTargets(near cursor: CGPoint) -> [AXTarget] {
        let bundleIdentifier = activeProfileIdentifier()
        let cacheKey = targetCache.makeKey(bundleIdentifier: bundleIdentifier)
        let scannedTargets = targetCache.targets(for: cacheKey, forceRefresh: false)
        let predictedTargets = shouldUseLayoutPredictions(realTargetCount: scannedTargets.count) ? layoutScanner.scanPredictedTargets() : []
        let visualTargets = scanVisionTargetsIfNeeded(realTargetCount: scannedTargets.count, predictedTargetCount: predictedTargets.count)
        lastPredictedTargetCount = predictedTargets.count
        lastVisualTargetCount = visualTargets.count
        cachedScannedTargetCount = scannedTargets.count

        let mergedTargets = TargetGraph.merge(accessibilityTargets: scannedTargets, predictedTargets: predictedTargets, visualTargets: visualTargets)
        return accessibilityService.isTrusted && mergedTargets.isEmpty ? emergencyScreenTargets(near: cursor) : mergedTargets
    }

    private func performanceTargetLimit() -> Int {
        isDebugOverlayVisible ? 36 : 24
    }

    private func effectiveTargetLimit(tuning: AssistanceTuning) -> Int {
        let configuredTargetLimit = max(currentProfile.maximumTargets, settingsStore.maximumTargets)
        return min(configuredTargetLimit, tuning.maximumTargets, performanceTargetLimit())
    }

    private func stabilizedIntentReferencePoint(cursor: CGPoint, origin: CGPoint, tuning: AssistanceTuning) -> CGPoint {
        let dx = cursor.x - origin.x
        let dy = cursor.y - origin.y
        let distance = hypot(dx, dy)
        guard distance >= tuning.deadZoneRadius else {
            stabilizedIntentPoint = nil
            return origin
        }

        let raw = cursor
        guard let previous = stabilizedIntentPoint else {
            stabilizedIntentPoint = raw
            return raw
        }

        let alpha = max(0.12, min(1.0, tuning.intentSmoothingAlpha))
        let smoothed = CGPoint(
            x: previous.x + (raw.x - previous.x) * alpha,
            y: previous.y + (raw.y - previous.y) * alpha
        )
        stabilizedIntentPoint = smoothed
        return smoothed
    }

    private func targetsInActiveIntentZone(targets: [AXTarget], origin: CGPoint, intentPoint: CGPoint, tuning: AssistanceTuning) -> [AXTarget] {
        let intent = CGVector(dx: intentPoint.x - origin.x, dy: intentPoint.y - origin.y)
        let intentLength = hypot(intent.dx, intent.dy)
        guard intentLength >= tuning.deadZoneRadius else { return [] }

        let normalizedIntent = CGVector(dx: intent.dx / intentLength, dy: intent.dy / intentLength)
        let minimumDot = cos(tuning.arcAngleRadians / 2.0)
        let filtered = targets.filter { target in
            let center = CGPoint(x: target.snapshot.frame.midX, y: target.snapshot.frame.midY)
            let targetVector = CGVector(dx: center.x - origin.x, dy: center.y - origin.y)
            let targetLength = hypot(targetVector.dx, targetVector.dy)
            guard targetLength > 1 else { return false }
            let dot = ((targetVector.dx / targetLength) * normalizedIntent.dx) + ((targetVector.dy / targetLength) * normalizedIntent.dy)
            return dot >= minimumDot
        }

        return filtered
    }

    private func screenDistanceBudget(from origin: CGPoint) -> CGFloat {
        let screen = NSScreen.screens.first { $0.frame.contains(origin) } ?? NSScreen.main
        guard let frame = screen?.frame else { return max(currentProfile.activationRadius, 1800) }
        return max(currentProfile.activationRadius, hypot(frame.width, frame.height))
    }

    private func activateTargetForOverlayClick(at point: CGPoint) {
        guard isOverlayVisible, !isPerformingActivation else { return }
        let origin = overlayOrigin ?? currentOverlayCenter()
        let tuning = currentTuning()
        let clickedInControlZone = hypot(point.x - origin.x, point.y - origin.y) <= tuning.controlRadius
        // Away from the dial, clicking a button means that button, even where another path crosses it.
        let clickedTarget = clickedInControlZone
            ? currentLatchedTarget()
            : pointerSnapSelector.select(from: cachedTargets, pointer: point, currentTargetID: nil, ignoredRoles: currentProfile.ignoredRoles)
                ?? targetHitByOverlayClick(at: point)
        guard let target = clickedTarget else { return }
        requestActivation(of: target)
    }

    private func startOverlayClickMonitoring() {
        stopOverlayClickMonitoring()
    }

    private func stopOverlayClickMonitoring() {
        if let globalMouseDownMonitor {
            NSEvent.removeMonitor(globalMouseDownMonitor)
            self.globalMouseDownMonitor = nil
        }
    }

    private func targetHitByOverlayClick(at point: CGPoint) -> AXTarget? {
        let origin = overlayOrigin ?? currentOverlayCenter()
        let candidates = rankedTargets.enumerated().compactMap { index, ranked -> (AXTarget, CGFloat)? in
            guard let target = targetsByID[ranked.targetID] else { return nil }
            let frame = target.snapshot.frame
            let endpoint = CGPoint(x: frame.midX, y: frame.midY)
            let endpointDistance = hypot(point.x - endpoint.x, point.y - endpoint.y)
            let pathDistance = distance(point, toRayFrom: origin, to: endpoint, index: index)
            let hitDistance = min(endpointDistance, pathDistance)
            let pathHitSlop = ranked.targetID == rankedTargets.first?.targetID ? CGFloat(58) : CGFloat(38)
            let endpointHitSlop = ranked.targetID == rankedTargets.first?.targetID ? CGFloat(72) : CGFloat(48)

            if endpointDistance <= endpointHitSlop || pathDistance <= pathHitSlop {
                return (target, hitDistance)
            }
            return nil
        }

        return candidates.min { $0.1 < $1.1 }?.0
    }

    private func angleFollowingTargets(
        _ candidates: [RankedTarget],
        targetsByID: [String: AXTarget],
        origin: CGPoint,
        intentPoint: CGPoint,
        limit: Int
    ) -> [RankedTarget] {
        let intentVector = CGVector(dx: intentPoint.x - origin.x, dy: intentPoint.y - origin.y)
        let intentLength = hypot(intentVector.dx, intentVector.dy)
        let tuning = currentTuning()
        guard intentLength >= tuning.deadZoneRadius else { return Array(candidates.prefix(limit)) }

        let normalizedIntent = CGVector(dx: intentVector.dx / intentLength, dy: intentVector.dy / intentLength)
        return candidates
            .sorted { lhs, rhs in
                let lhsScore = angularFollowScore(lhs, targetsByID: targetsByID, origin: origin, intent: normalizedIntent)
                let rhsScore = angularFollowScore(rhs, targetsByID: targetsByID, origin: origin, intent: normalizedIntent)
                if lhsScore == rhsScore {
                    return lhs.score > rhs.score
                }
                return lhsScore > rhsScore
            }
            .prefix(limit)
            .map { $0 }
    }

    private func angularFollowScore(
        _ ranked: RankedTarget,
        targetsByID: [String: AXTarget],
        origin: CGPoint,
        intent: CGVector
    ) -> Double {
        guard let target = targetsByID[ranked.targetID] else { return -1 }
        let center = CGPoint(x: target.snapshot.frame.midX, y: target.snapshot.frame.midY)
        let targetVector = CGVector(dx: center.x - origin.x, dy: center.y - origin.y)
        let targetLength = hypot(targetVector.dx, targetVector.dy)
        guard targetLength > 1 else { return -1 }

        let dot = ((targetVector.dx / targetLength) * intent.dx) + ((targetVector.dy / targetLength) * intent.dy)
        let sourceBoost: Double
        switch target.snapshot.source {
        case .accessibility:
            sourceBoost = 0.16
        case .visual:
            sourceBoost = 0.10
        case .predicted, .learned:
            sourceBoost = 0.06
        case .fallback:
            sourceBoost = 0.02
        }
        return Double(dot) + sourceBoost + ranked.score * 0.18
    }

    private func currentLatchedTarget() -> AXTarget? {
        guard let best = rankedTargets.first else { return nil }
        return targetsByID[best.targetID]
    }

    private func updateDwellAutomation(now: Date, intentPoint: CGPoint, tuning: AssistanceTuning) -> AXTarget? {
        let isRearmed = rearmGate.allowsActivation(at: intentPoint, movingAtLeast: tuning.rearmDistance)

        if now < dwellCooldownUntil {
            interactionTiming = InteractionTiming(statusText: "Clicked")
            return nil
        }

        if autoClickedTargetID != nil {
            resetDwellAutomation()
            return nil
        }

        guard isRearmed else {
            let prompt = confirmationGate.isWaitingForConfirmation
                ? "Move off, then back to confirm"
                : "Move to aim"
            resetDwellAutomation(statusText: confirmationGate.isWaitingForConfirmation ? "Confirm" : "Move")
            interactionTiming.prompt = prompt
            return nil
        }

        guard let best = rankedTargets.first else {
            resetDwellAutomation()
            return nil
        }

        if let latchedTargetID, targetsByID[latchedTargetID] == nil {
            resetDwellAutomation()
        }

        if let latchedTargetID, latchedTargetID != best.targetID {
            resetDwellAutomation()
        }

        let activeTargetID = best.targetID
        guard let target = targetsByID[activeTargetID] else {
            resetDwellAutomation()
            return nil
        }

        if dwellTargetID != activeTargetID {
            dwellTargetID = activeTargetID
            dwellStartedAt = now
            autoClickedTargetID = nil
        }

        let startedAt = dwellStartedAt ?? now
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        if elapsed >= tuning.latchDelay, latchedTargetID == nil {
            latchedTargetID = activeTargetID
        }
        let shouldClick = elapsed >= tuning.autoClickDelay && autoClickedTargetID != activeTargetID && !isPerformingActivation
        interactionTiming = InteractionTiming(
            targetTitle: displayName(for: target.snapshot),
            latchElapsed: elapsed,
            latchDuration: tuning.latchDelay,
            clickElapsed: elapsed,
            clickDuration: tuning.autoClickDelay,
            isLatched: elapsed >= tuning.latchDelay,
            isClicking: shouldClick
        )

        guard shouldClick else { return nil }
        autoClickedTargetID = activeTargetID
        return target
    }

    private func resetDwellAutomation() {
        resetDwellAutomation(statusText: nil)
    }

    private func resetDwellAutomation(statusText: String?) {
        dwellTargetID = nil
        latchedTargetID = nil
        dwellStartedAt = nil
        autoClickedTargetID = nil
        interactionTiming = InteractionTiming(statusText: statusText)
    }

    private func markTargetActivated(_ target: AXTarget, statusText: String) {
        let tuning = currentTuning()
        // A coordinate click moves the pointer onto the target, so start smoothing and waiting from there.
        stabilizedIntentPoint = nil
        rearmGate.hold(at: NSEvent.mouseLocation)
        let key = stableKey(for: target)
        recentActivationKeys.removeAll { $0 == key }
        recentActivationKeys.insert(key, at: 0)
        recentActivationKeys = Array(recentActivationKeys.prefix(3))
        dwellTargetID = target.id
        latchedTargetID = target.id
        dwellStartedAt = Date()
        autoClickedTargetID = target.id
        interactionTiming = InteractionTiming(
            targetTitle: displayName(for: target.snapshot),
            latchElapsed: tuning.latchDelay,
            latchDuration: tuning.latchDelay,
            clickElapsed: tuning.autoClickDelay,
            clickDuration: tuning.autoClickDelay,
            isLatched: true,
            isClicking: false,
            statusText: statusText
        )
    }

    /// Away from the dial, the control under the pointer wins over the one that best matches the angle.
    private func promotePointedTargetIfNeeded(
        _ ranked: [RankedTarget],
        targets: [AXTarget],
        origin: CGPoint,
        intentPoint: CGPoint,
        tuning: AssistanceTuning,
        limit: Int
    ) -> [RankedTarget] {
        guard hypot(intentPoint.x - origin.x, intentPoint.y - origin.y) > tuning.controlRadius,
              let pointed = pointerSnapSelector.select(
                  from: targets,
                  pointer: intentPoint,
                  currentTargetID: pointedTargetID,
                  ignoredRoles: currentProfile.ignoredRoles
              )
        else {
            pointedTargetID = nil
            return ranked
        }

        pointedTargetID = pointed.id
        var reordered = ranked
        let promoted: RankedTarget
        if let index = reordered.firstIndex(where: { $0.targetID == pointed.id }) {
            promoted = reordered.remove(at: index)
        } else if let nearest = nearestVisibleTargets(from: [pointed], cursor: intentPoint).first {
            promoted = nearest
        } else {
            return ranked
        }
        reordered.insert(promoted, at: 0)
        return Array(reordered.prefix(limit))
    }

    private func recentActivationIDs(in targets: [AXTarget]) -> [String] {
        guard !recentActivationKeys.isEmpty else { return [] }
        return recentActivationKeys.compactMap { key in
            targets.first { stableKey(for: $0) == key }?.id
        }
    }

    private func promoteLatchedTargetIfNeeded(_ targets: [RankedTarget]) -> [RankedTarget] {
        guard let latchedTargetID,
              let index = targets.firstIndex(where: { $0.targetID == latchedTargetID }),
              index > 0
        else {
            return targets
        }

        var reordered = targets
        let latched = reordered.remove(at: index)
        reordered.insert(latched, at: 0)
        return reordered
    }

    private func displayName(for snapshot: AXTargetSnapshot) -> String {
        if let title = snapshot.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        if let identifier = snapshot.identifier, !identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return identifier
        }
        return snapshot.role
    }

    private func distance(_ point: CGPoint, toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else {
            return hypot(point.x - start.x, point.y - start.y)
        }

        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        let projection = CGPoint(x: start.x + t * dx, y: start.y + t * dy)
        return hypot(point.x - projection.x, point.y - projection.y)
    }

    private func distance(_ point: CGPoint, toRayFrom center: CGPoint, to endpoint: CGPoint, index: Int) -> CGFloat {
        let start = rayStartPoint(from: center, to: endpoint)
        let controls = rayControlPoints(from: start, to: endpoint, index: index)
        var minimum = CGFloat.greatestFiniteMagnitude
        var previous = start

        for step in 1...36 {
            let t = CGFloat(step) / 36.0
            let next = cubicPoint(t: t, start: start, control1: controls.0, control2: controls.1, end: endpoint)
            minimum = min(minimum, distance(point, toSegmentFrom: previous, to: next))
            previous = next
        }

        return minimum
    }

    private func rayStartPoint(from center: CGPoint, to target: CGPoint) -> CGPoint {
        let dx = target.x - center.x
        let dy = target.y - center.y
        let distance = max(hypot(dx, dy), 1)
        let radius: CGFloat = 88
        return CGPoint(
            x: center.x + (dx / distance) * radius,
            y: center.y + (dy / distance) * radius
        )
    }

    private func rayControlPoints(from start: CGPoint, to end: CGPoint, index: Int) -> (CGPoint, CGPoint) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = max(hypot(dx, dy), 1)
        let normal = CGPoint(x: -dy / distance, y: dx / distance)
        let tangent = CGPoint(x: dx / distance, y: dy / distance)
        let handedness: CGFloat = index.isMultiple(of: 2) ? 1 : -1
        let spiralAmount = min(max(distance * 0.18, 44), 210)
        let lane = sin(CGFloat(index) * 1.73) * handedness

        let control1 = CGPoint(
            x: start.x + tangent.x * distance * 0.30 + normal.x * spiralAmount * 0.52 * handedness,
            y: start.y + tangent.y * distance * 0.30 + normal.y * spiralAmount * 0.52 * handedness
        )
        let control2 = CGPoint(
            x: end.x - tangent.x * distance * 0.28 + normal.x * spiralAmount * 0.16 * lane,
            y: end.y - tangent.y * distance * 0.28 + normal.y * spiralAmount * 0.16 * lane
        )
        return (control1, control2)
    }

    private func cubicPoint(t: CGFloat, start: CGPoint, control1: CGPoint, control2: CGPoint, end: CGPoint) -> CGPoint {
        let oneMinusT = 1 - t
        let a = oneMinusT * oneMinusT * oneMinusT
        let b = 3 * oneMinusT * oneMinusT * t
        let c = 3 * oneMinusT * t * t
        let d = t * t * t
        return CGPoint(
            x: a * start.x + b * control1.x + c * control2.x + d * end.x,
            y: a * start.y + b * control1.y + c * control2.y + d * end.y
        )
    }

    private func currentOverlayCenter() -> CGPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let frame = screen?.frame else { return mouse }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func frontmostBundleIdentifier() -> String {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "Default"
    }

    private func activeProfileIdentifier() -> String {
        let selected = settingsStore.selectedProfile
        if selected == "Auto" {
            return NSWorkspace.shared.frontmostApplication?.localizedName ?? frontmostBundleIdentifier()
        }
        return selected
    }

    private func shouldUseLayoutPredictions(realTargetCount: Int) -> Bool {
        guard accessibilityService.isTrusted else { return false }

        let appName = NSWorkspace.shared.frontmostApplication?.localizedName?.lowercased() ?? ""
        let bundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? ""
        let canvasHeavyApps = ["blender", "photoshop", "figma", "unity", "unreal", "resolve"]

        if canvasHeavyApps.contains(where: { appName.contains($0) || bundleIdentifier.contains($0) }) {
            return true
        }

        // When AX is rich, predictions become visual noise. Use them only to fill sparse maps.
        return realTargetCount < 24
    }

    private func scanVisionTargetsIfNeeded(realTargetCount: Int, predictedTargetCount: Int) -> [AXTarget] {
        guard accessibilityService.isTrusted else { return [] }

        let appName = NSWorkspace.shared.frontmostApplication?.localizedName?.lowercased() ?? ""
        let bundleIdentifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? ""
        let canvasHeavyApps = ["blender", "photoshop", "figma", "unity", "unreal", "resolve"]
        let shouldScan = realTargetCount < 48 || predictedTargetCount > 0 || canvasHeavyApps.contains { appName.contains($0) || bundleIdentifier.contains($0) }
        guard shouldScan else {
            lastVisionTargets = []
            return []
        }

        let now = Date()
        guard now.timeIntervalSince(lastVisionScanAt) > 3.0 else {
            return lastVisionTargets
        }

        lastVisionScanAt = now
        lastVisionTargets = visionScanner.scanVisualTargets(maxResults: 24)
        return lastVisionTargets
    }

    private func nearestVisibleTargets(from targets: [AXTarget], cursor: CGPoint) -> [RankedTarget] {
        let visibleTargets = targets.filter { $0.snapshot.enabled && $0.snapshot.isVisible }
        let profileFilteredTargets = visibleTargets.filter { !currentProfile.ignoredRoles.contains($0.snapshot.role) }
        let candidates = profileFilteredTargets.isEmpty ? visibleTargets : profileFilteredTargets

        return candidates
            .map { target in
                let center = CGPoint(x: target.snapshot.frame.midX, y: target.snapshot.frame.midY)
                let distance = hypot(center.x - cursor.x, center.y - cursor.y)
                let confidence = max(0.25, min(0.78, 1.0 - Double(distance / 1600.0)))
                return RankedTarget(
                    targetID: target.id,
                    score: confidence,
                    confidence: confidence,
                    distance: Double(distance),
                    predictedPoint: cursor
                )
            }
            .sorted { $0.distance < $1.distance }
            .prefix(min(max(currentProfile.maximumTargets, settingsStore.maximumTargets), performanceTargetLimit()))
            .map { $0 }
    }

    private func emergencyScreenTargets(near cursor: CGPoint) -> [AXTarget] {
        let screenFrame = NSScreen.screens.first(where: { $0.frame.contains(cursor) })?.frame ?? NSScreen.main?.frame ?? .zero
        let points: [(String, CGPoint)] = [
            ("Screen Top Left", CGPoint(x: screenFrame.minX + 140, y: screenFrame.maxY - 90)),
            ("Screen Top Center", CGPoint(x: screenFrame.midX, y: screenFrame.maxY - 90)),
            ("Screen Top Right", CGPoint(x: screenFrame.maxX - 140, y: screenFrame.maxY - 90)),
            ("Screen Center", CGPoint(x: screenFrame.midX, y: screenFrame.midY)),
            ("Screen Lower Left", CGPoint(x: screenFrame.minX + 180, y: screenFrame.minY + 180)),
            ("Screen Lower Right", CGPoint(x: screenFrame.maxX - 180, y: screenFrame.minY + 180))
        ]

        return points.map { title, point in
            let frame = CGRect(x: point.x - 20, y: point.y - 20, width: 40, height: 40)
            let snapshot = AXTargetSnapshot(
                pid: ProcessInfo.processInfo.processIdentifier,
                bundleIdentifier: "Auphen.EmergencyFallback",
                frame: frame,
                role: "AXButton",
                title: title,
                identifier: "emergency.\(title.replacingOccurrences(of: " ", with: "-").lowercased())",
                enabled: true,
                source: .fallback,
                confidence: 0.35
            )
            return AXTarget(snapshot: snapshot, element: nil)
        }
    }

    private func accessibilityDebugMessage(scannedTargets: Int, renderedTargets: Int) -> String {
        let diagnostics = accessibilityService.lastDiagnostics
        let fallback = diagnostics.fallbackReason.map { " fallback=\($0)" } ?? ""
        let mode: String
        if !diagnostics.isTrusted {
            mode = "permission-needed"
        } else if diagnostics.isUsingFallback || diagnostics.acceptedTargetCount == 0 {
            mode = "fallback"
        } else {
            mode = "real"
        }
        return "mode=\(mode) trusted=\(diagnostics.isTrusted) app=\(diagnostics.appName) roots=\(diagnostics.rootCount) visited=\(diagnostics.visitedCount) accepted=\(diagnostics.acceptedTargetCount) predicted=\(lastPredictedTargetCount) visual=\(lastVisualTargetCount) fallbackTargets=\(diagnostics.fallbackTargetCount) scanned=\(scannedTargets) rendered=\(renderedTargets)\(fallback)"
    }
}

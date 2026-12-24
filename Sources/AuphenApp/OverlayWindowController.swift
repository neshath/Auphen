import AppKit
import QuartzCore
import AuphenCore

@MainActor
final class OverlayWindowController {
    private let renderingEngine: RenderingEngine
    private let window: NSWindow
    private let overlayView: OverlayView

    var onActivationClick: ((CGPoint) -> Void)? {
        get { overlayView.onActivationClick }
        set { overlayView.onActivationClick = newValue }
    }

    var onCancel: (() -> Void)? {
        get { overlayView.onCancel }
        set { overlayView.onCancel = newValue }
    }

    var onOpenSettings: (() -> Void)? {
        get { overlayView.onOpenSettings }
        set { overlayView.onOpenSettings = newValue }
    }

    var onRecenter: (() -> Void)? {
        get { overlayView.onRecenter }
        set { overlayView.onRecenter = newValue }
    }

    init(renderingEngine: RenderingEngine) {
        self.renderingEngine = renderingEngine
        self.overlayView = OverlayView()
        self.window = OverlayWindow(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        window.level = .statusBar + 1
        window.contentView = overlayView
        window.orderOut(nil)
    }

    /// Opens on the screen that holds the pointer, which is not always the main one.
    func show(at point: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) ?? NSScreen.main else { return }
        window.setFrame(screen.frame, display: true)
        window.ignoresMouseEvents = false
        window.orderFrontRegardless()
    }

    func hide() {
        window.ignoresMouseEvents = true
        window.orderOut(nil)
        overlayView.clear()
    }

    func setHitTestingEnabled(_ isEnabled: Bool) {
        window.ignoresMouseEvents = !isEnabled
    }

    func ensureVisible() {
        window.ignoresMouseEvents = false
        window.orderFrontRegardless()
    }

    func render(
        cursorPosition: CGPoint,
        rankedTargets: [RankedTarget],
        targetsByID: [String: AXTarget],
        profile: AppProfile,
        showLabels: Bool,
        interactionTiming: InteractionTiming,
        debugMessage: String?
    ) {
        let localCursorPosition = window.convertPoint(fromScreen: cursorPosition)
        let localTargetsByID = Dictionary(uniqueKeysWithValues: targetsByID.map { id, target in
            (id, target.translatedForOverlayWindow(window))
        })

        overlayView.render(
            renderingEngine: renderingEngine,
            cursorPosition: localCursorPosition,
            rankedTargets: rankedTargets,
            targetsByID: localTargetsByID,
            profile: profile,
            showLabels: showLabels,
            interactionTiming: interactionTiming,
            debugMessage: debugMessage
        )
    }
}

private extension AXTarget {
    @MainActor
    func translatedForOverlayWindow(_ window: NSWindow) -> AXTarget {
        let screenFrame = snapshot.frame
        let lowerLeft = window.convertPoint(fromScreen: CGPoint(x: screenFrame.minX, y: screenFrame.minY))
        let upperRight = window.convertPoint(fromScreen: CGPoint(x: screenFrame.maxX, y: screenFrame.maxY))
        let localFrame = CGRect(
            x: min(lowerLeft.x, upperRight.x),
            y: min(lowerLeft.y, upperRight.y),
            width: abs(upperRight.x - lowerLeft.x),
            height: abs(upperRight.y - lowerLeft.y)
        )

        let translatedSnapshot = AXTargetSnapshot(
            id: snapshot.id,
            pid: snapshot.pid,
            bundleIdentifier: snapshot.bundleIdentifier,
            frame: localFrame,
            role: snapshot.role,
            title: snapshot.title,
            identifier: snapshot.identifier,
            enabled: snapshot.enabled,
            isVisible: snapshot.isVisible,
            lastSeen: snapshot.lastSeen,
            source: snapshot.source,
            confidence: snapshot.confidence
        )
        return AXTarget(snapshot: translatedSnapshot, element: element)
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayView: NSView {
    private let rootLayer = CALayer()
    private var activeRenderLayer: CALayer?
    private var lastCursorPosition: CGPoint?
    var onActivationClick: ((CGPoint) -> Void)?
    var onCancel: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onRecenter: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        layer = rootLayer
        rootLayer.frame = bounds
        rootLayer.masksToBounds = false
        rootLayer.backgroundColor = NSColor.clear.cgColor
    }

    override func layout() {
        super.layout()
        rootLayer.frame = bounds
        activeRenderLayer?.frame = bounds
    }

    func clear() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        activeRenderLayer = nil
        lastCursorPosition = nil
        CATransaction.commit()
    }

    func render(
        renderingEngine: RenderingEngine,
        cursorPosition: CGPoint,
        rankedTargets: [RankedTarget],
        targetsByID: [String: AXTarget],
        profile: AppProfile,
        showLabels: Bool,
        interactionTiming: InteractionTiming,
        debugMessage: String?
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lastCursorPosition = cursorPosition

        let previousLayer = activeRenderLayer
        let nextLayer = CALayer()
        nextLayer.frame = bounds
        nextLayer.bounds = bounds
        nextLayer.masksToBounds = false
        nextLayer.backgroundColor = NSColor.clear.cgColor

        renderingEngine.render(
            in: nextLayer,
            cursorPosition: cursorPosition,
            rankedTargets: rankedTargets,
            targetsByID: targetsByID,
            profile: profile,
            showLabels: showLabels,
            interactionTiming: interactionTiming,
            debugMessage: debugMessage
        )

        rootLayer.addSublayer(nextLayer)
        activeRenderLayer = nextLayer
        previousLayer?.removeFromSuperlayer()
        CATransaction.commit()
    }

    override func mouseDown(with event: NSEvent) {
        if handleCapsuleClick(at: event.locationInWindow) {
            return
        }
        onActivationClick?(screenPoint(for: event))
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func otherMouseDown(with event: NSEvent) {
        onCancel?()
    }

    private func screenPoint(for event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
    }

    private func handleCapsuleClick(at point: CGPoint) -> Bool {
        guard let action = capsuleAction(at: point) else { return false }

        switch action {
        case .settings:
            onOpenSettings?()
        case .recenter:
            onRecenter?()
        case .close:
            onCancel?()
        }
        return true
    }

    private func capsuleAction(at point: CGPoint) -> CapsuleAction? {
        guard let cursor = lastCursorPosition else { return nil }
        let frame = clampedFrame(
            CGRect(x: cursor.x - 540, y: cursor.y + 168, width: 392, height: 76),
            in: bounds,
            margin: 28
        )
        guard frame.insetBy(dx: -8, dy: -8).contains(point) else { return nil }

        let settingsCenter = CGPoint(x: frame.maxX - 142, y: frame.midY)
        let recenterCenter = CGPoint(x: frame.maxX - 92, y: frame.midY)
        let closeCenter = CGPoint(x: frame.maxX - 36, y: frame.midY)
        let hitRadius: CGFloat = 24

        if hypot(point.x - settingsCenter.x, point.y - settingsCenter.y) <= hitRadius {
            return .settings
        }
        if hypot(point.x - recenterCenter.x, point.y - recenterCenter.y) <= hitRadius {
            return .recenter
        }
        if hypot(point.x - closeCenter.x, point.y - closeCenter.y) <= hitRadius {
            return .close
        }

        return nil
    }

    private func clampedFrame(_ frame: CGRect, in bounds: CGRect, margin: CGFloat) -> CGRect {
        guard !bounds.isEmpty else { return frame }
        var next = frame
        if next.minX < bounds.minX + margin {
            next.origin.x = bounds.minX + margin
        }
        if next.maxX > bounds.maxX - margin {
            next.origin.x = bounds.maxX - margin - next.width
        }
        if next.minY < bounds.minY + margin {
            next.origin.y = bounds.minY + margin
        }
        if next.maxY > bounds.maxY - margin {
            next.origin.y = bounds.maxY - margin - next.height
        }
        return next
    }
}

private enum CapsuleAction {
    case settings
    case recenter
    case close
}

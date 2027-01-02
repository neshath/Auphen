import Foundation
import AppKit
import CoreGraphics
import QuartzCore

public struct BezierGenerator {
    public init() {}

    public func path(from start: CGPoint, to end: CGPoint, curvature: CGFloat = 0.24) -> CGPath {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = max(hypot(dx, dy), 1)
        let normal = CGPoint(x: -dy / distance, y: dx / distance)
        let offset = min(max(distance * curvature, 20), 220)
        let control1 = CGPoint(x: start.x + dx * 0.33 + normal.x * offset, y: start.y + dy * 0.33 + normal.y * offset)
        let control2 = CGPoint(x: start.x + dx * 0.66 - normal.x * offset, y: start.y + dy * 0.66 - normal.y * offset)

        let path = CGMutablePath()
        path.move(to: start)
        path.addCurve(to: end, control1: control1, control2: control2)
        return path
    }
}

public final class LayerPool {
    private var pathLayers: [String: CAShapeLayer] = [:]
    private var textLayers: [String: CATextLayer] = [:]

    public init() {}

    public func pathLayer(for id: String) -> CAShapeLayer {
        if let layer = pathLayers[id] { return layer }
        let layer = CAShapeLayer()
        layer.fillColor = nil
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        pathLayers[id] = layer
        return layer
    }

    public func labelLayer(for id: String) -> CATextLayer {
        if let layer = textLayers[id] { return layer }
        let layer = CATextLayer()
        layer.alignmentMode = .left
        layer.truncationMode = .end
        layer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        textLayers[id] = layer
        return layer
    }

    public func purge(missingIDs: Set<String>) {
        pathLayers.keys.filter { !missingIDs.contains($0) }.forEach { pathLayers.removeValue(forKey: $0) }
        textLayers.keys.filter { !missingIDs.contains($0) }.forEach { textLayers.removeValue(forKey: $0) }
    }
}

/// Finds room for the name of a button, so that it never covers another button or seems to name it.
/// The Linux and Windows version follows the same rules, in `desktop/app/src/paint.rs`.
struct LabelPlacer {
    /// Between a name and its own button. Other buttons stay at least this far away, so a name is
    /// never closer to the wrong one.
    static let gap: CGFloat = 10

    let bounds: CGRect
    let buttons: [CGRect]
    /// What the overlay shows already, such as the panels and the names placed so far.
    private(set) var drawn: [CGRect]

    init(bounds: CGRect, buttons: [CGRect], drawn: [CGRect] = []) {
        self.bounds = bounds
        self.buttons = buttons
        self.drawn = drawn
    }

    /// Beside the button, on the path side first, and otherwise above or below it. Nil without room.
    mutating func placeName(_ size: CGSize, for button: CGRect, dial: CGPoint) -> CGRect? {
        let screen = bounds.insetBy(dx: 8, dy: 8)
        let besideY = button.midY - size.height / 2
        let middleX = max(screen.minX, min(button.midX - size.width / 2, screen.maxX - size.width))
        let right = CGPoint(x: button.maxX + Self.gap, y: besideY)
        let left = CGPoint(x: button.minX - Self.gap - size.width, y: besideY)
        let above = CGPoint(x: middleX, y: button.maxY + Self.gap)
        let below = CGPoint(x: middleX, y: button.minY - Self.gap - size.height)
        let sides = button.midX < dial.x ? [right, left] : [left, right]
        // Away from the dial first, so the name does not hide the path.
        let ends = button.midY > dial.y ? [above, below] : [below, above]
        // Rows of a list are close together, so a name beside a button may come nearer to the next row.
        let candidates = sides.map { (origin: $0, clear: CGFloat(4)) } + ends.map { (origin: $0, clear: Self.gap) }
        let others = neighbours(of: button)

        for candidate in candidates {
            let place = CGRect(origin: candidate.origin, size: size)
            guard place.minX >= screen.minX, place.maxX <= screen.maxX, place.minY >= screen.minY, place.maxY <= screen.maxY,
                  !Self.tooClose(place, button, dx: 0, dy: 0),
                  !others.contains(where: { Self.tooClose(place, $0, dx: Self.gap, dy: candidate.clear) }),
                  !drawn.contains(where: { Self.tooClose(place, $0, dx: 4, dy: 4) })
            else { continue }
            drawn.append(place)
            return place
        }
        return nil
    }

    /// The card of the selected button always shows. A line joins it to the button, so without free
    /// room it goes where it hides the fewest buttons.
    mutating func placeCard(_ size: CGSize, for button: CGRect, dial: CGPoint) -> CGRect {
        let screen = bounds.insetBy(dx: 22, dy: 22)
        let rise = min(button.height / 2 + Self.gap, 70)
        let right = button.midX + 24
        let left = button.midX - 24 - size.width
        let columns = button.midX < dial.x ? [right, left] : [left, right]
        let rows = [button.midY + rise, button.midY - rise - size.height]
        let avoid = neighbours(of: button) + [button] + drawn
        let hidden = { (place: CGRect) in avoid.filter { Self.tooClose(place, $0, dx: 0, dy: 0) }.count }

        var best: (place: CGRect, hidden: Int)?
        for y in rows {
            for x in columns {
                let origin = CGPoint(
                    x: max(screen.minX, min(x, screen.maxX - size.width)),
                    y: max(screen.minY, min(y, screen.maxY - size.height))
                )
                let place = CGRect(origin: origin, size: size)
                let count = hidden(place)
                if count < best?.hidden ?? .max {
                    best = (place, count)
                }
            }
        }
        let place = best?.place ?? CGRect(origin: CGPoint(x: right, y: rows[0]), size: size)
        drawn.append(place)
        return place
    }

    /// A list row around the button, or the text inside it, is not a neighbour.
    private func neighbours(of button: CGRect) -> [CGRect] {
        buttons.filter { !$0.contains(button) && !button.contains(CGPoint(x: $0.midX, y: $0.midY)) }
    }

    private static func tooClose(_ a: CGRect, _ b: CGRect, dx: CGFloat, dy: CGFloat) -> Bool {
        a.minX < b.maxX + dx && a.maxX + dx > b.minX && a.minY < b.maxY + dy && a.maxY + dy > b.minY
    }
}

public final class RenderingEngine {
    public let layerPool = LayerPool()
    private let highlightLayer = CAShapeLayer()
    private let startedAt = CACurrentMediaTime()
    private let cyan = NSColor(calibratedRed: 0.10, green: 0.78, blue: 1.0, alpha: 1.0)
    private let electricBlue = NSColor(calibratedRed: 0.35, green: 0.62, blue: 1.0, alpha: 1.0)
    private let violet = NSColor(calibratedRed: 0.68, green: 0.24, blue: 1.0, alpha: 1.0)
    private let pearl = NSColor(calibratedRed: 0.90, green: 0.97, blue: 1.0, alpha: 1.0)

    public init() {
        highlightLayer.fillColor = nil
        highlightLayer.lineCap = .round
        highlightLayer.lineJoin = .round
    }

    public func render(
        in rootLayer: CALayer,
        cursorPosition: CGPoint,
        rankedTargets: [RankedTarget],
        targetsByID: [String: AXTarget],
        profile: AppProfile,
        showLabels: Bool,
        interactionTiming: InteractionTiming = .idle,
        debugMessage: String? = nil
    ) {
        let visibleIDs = Set(rankedTargets.prefix(profile.maximumTargets).map(\.targetID))
        layerPool.purge(missingIDs: visibleIDs)
        renderAmbientBloom(in: rootLayer, at: cursorPosition)
        renderCursorPearl(in: rootLayer, at: cursorPosition)

        guard !rankedTargets.isEmpty else {
            let foundNothing = targetsByID.isEmpty
            renderStatusHUD(
                in: rootLayer,
                near: cursorPosition,
                title: foundNothing ? "No buttons found" : "Auphen Active",
                detail: debugMessage ?? (foundNothing
                    ? "This app does not describe its buttons, or Auphen still needs the Accessibility permission."
                    : "Move 3 px from center in any direction to map that 360-degree arc.")
            )
            return
        }

        let elapsed = CACurrentMediaTime() - startedAt
        var names: [(target: AXTargetSnapshot, ranked: RankedTarget, color: NSColor)] = []

        for (index, ranked) in rankedTargets.prefix(profile.maximumTargets).enumerated() {
            guard let target = targetsByID[ranked.targetID] else { continue }
            let isLatched = index == 0
            let frame = target.snapshot.frame
            let center = CGPoint(x: frame.midX, y: frame.midY)
            let rayStart = rayStartPoint(from: cursorPosition, to: center)
            let path = spiralPath(
                from: rayStart,
                to: center,
                index: index,
                elapsed: elapsed,
                speed: profile.animationSpeed
            )
            let color = rayColor(for: target.snapshot, targetCenter: center, cursorPosition: cursorPosition, confidence: ranked.confidence)

            renderLayeredRay(
                in: rootLayer,
                path: path,
                color: color,
                confidence: ranked.confidence,
                baseWidth: profile.pathWidth,
                isLatched: isLatched,
                index: index,
                elapsed: elapsed,
                speed: profile.animationSpeed
            )

            renderTargetNode(
                in: rootLayer,
                at: center,
                confidence: ranked.confidence,
                color: color,
                source: target.snapshot.source,
                isLatched: isLatched
            )

            if isLatched || (showLabels && shouldShowLabel(for: target.snapshot, ranked: ranked, index: index)) {
                names.append((target.snapshot, ranked, color))
            }
        }

        // Above every path, strongest first. A name without room is left out.
        var placer = LabelPlacer(
            bounds: rootLayer.bounds,
            buttons: targetsByID.values.map(\.snapshot).filter { !PointerSnapSelector.containerRoles.contains($0.role) }.map(\.frame),
            drawn: [
                CGRect(x: cursorPosition.x - 88, y: cursorPosition.y - 88, width: 176, height: 176),
                capsuleFrame(near: cursorPosition, in: rootLayer.bounds),
                metricsFrame(near: cursorPosition, in: rootLayer.bounds)
            ]
        )
        let selectedID = rankedTargets.first?.targetID
        for name in names {
            let title = displayName(for: name.target)
            if name.target.id == selectedID {
                renderLatchedTargetPopup(
                    in: rootLayer,
                    target: name.target,
                    ranked: name.ranked,
                    frame: placer.placeCard(cardSize(for: name.target), for: name.target.frame, dial: cursorPosition),
                    color: name.color
                )
            } else if let frame = placer.placeName(chipSize(for: title), for: name.target.frame, dial: cursorPosition) {
                renderLabelChip(in: rootLayer, text: title, frame: frame, color: name.color)
            }
        }

        renderAuphenCapsule(in: rootLayer, near: cursorPosition)
        renderMetricsHUD(
            in: rootLayer,
            near: cursorPosition,
            rankedTargets: rankedTargets,
            targetsByID: targetsByID,
            interactionTiming: interactionTiming
        )

        if let debugMessage {
            renderStatusHUD(
                in: rootLayer,
                near: cursorPosition,
                title: "Auphen Debug",
                detail: debugMessage
            )
        }
    }

    private func renderAmbientBloom(in rootLayer: CALayer, at point: CGPoint) {
        let frame = CGRect(x: point.x - 150, y: point.y - 150, width: 300, height: 300)
        let bloom = CAGradientLayer()
        bloom.frame = frame
        bloom.type = .radial
        bloom.colors = [
            pearl.withAlphaComponent(0.22).cgColor,
            cyan.withAlphaComponent(0.16).cgColor,
            violet.withAlphaComponent(0.09).cgColor,
            NSColor.clear.cgColor
        ]
        bloom.locations = [0, 0.32, 0.62, 1]
        rootLayer.addSublayer(bloom)
    }

    private func renderCursorPearl(in rootLayer: CALayer, at point: CGPoint) {
        renderRotatingCompass(in: rootLayer, at: point)

        let controlFrame = CGRect(x: point.x - 118, y: point.y - 118, width: 236, height: 236)
        let controlZone = CAGradientLayer()
        controlZone.frame = controlFrame
        controlZone.type = .radial
        controlZone.colors = [
            NSColor.white.withAlphaComponent(0.18).cgColor,
            cyan.withAlphaComponent(0.075).cgColor,
            NSColor.clear.cgColor
        ]
        controlZone.locations = [0.0, 0.68, 1.0]
        let controlMask = CAShapeLayer()
        controlMask.path = CGPath(ellipseIn: controlZone.bounds, transform: nil)
        controlZone.mask = controlMask
        rootLayer.addSublayer(controlZone)

        let controlRim = CAShapeLayer()
        controlRim.path = CGPath(ellipseIn: controlFrame, transform: nil)
        controlRim.fillColor = nil
        controlRim.strokeColor = pearl.withAlphaComponent(0.34).cgColor
        controlRim.lineWidth = 1.2
        controlRim.lineDashPattern = [5, 10]
        controlRim.shadowColor = cyan.cgColor
        controlRim.shadowOpacity = 0.56
        controlRim.shadowRadius = 12
        controlRim.shadowOffset = .zero
        rootLayer.addSublayer(controlRim)

        let glassHighlight = CAShapeLayer()
        let highlightPath = CGMutablePath()
        highlightPath.addArc(
            center: point,
            radius: 102,
            startAngle: CGFloat.pi * 0.68,
            endAngle: CGFloat.pi * 1.22,
            clockwise: false
        )
        glassHighlight.path = highlightPath
        glassHighlight.fillColor = nil
        glassHighlight.strokeColor = NSColor.white.withAlphaComponent(0.42).cgColor
        glassHighlight.lineWidth = 2.0
        glassHighlight.lineCap = .round
        glassHighlight.shadowColor = NSColor.white.cgColor
        glassHighlight.shadowOpacity = 0.42
        glassHighlight.shadowRadius = 10
        glassHighlight.shadowOffset = .zero
        rootLayer.addSublayer(glassHighlight)

        let haloFrame = CGRect(x: point.x - 66, y: point.y - 66, width: 132, height: 132)
        let halo = CAShapeLayer()
        halo.path = CGPath(ellipseIn: haloFrame, transform: nil)
        halo.fillColor = pearl.withAlphaComponent(0.11).cgColor
        halo.strokeColor = pearl.withAlphaComponent(0.42).cgColor
        halo.lineWidth = 1.6
        halo.shadowColor = cyan.cgColor
        halo.shadowOpacity = 0.95
        halo.shadowRadius = 34
        halo.shadowOffset = .zero
        rootLayer.addSublayer(halo)

        let outer = CAShapeLayer()
        outer.path = CGPath(ellipseIn: CGRect(x: point.x - 44, y: point.y - 44, width: 88, height: 88), transform: nil)
        outer.fillColor = NSColor.white.withAlphaComponent(0.08).cgColor
        outer.strokeColor = NSColor.white.withAlphaComponent(0.64).cgColor
        outer.lineWidth = 1.5
        outer.shadowColor = violet.cgColor
        outer.shadowOpacity = 0.48
        outer.shadowRadius = 20
        outer.shadowOffset = .zero
        rootLayer.addSublayer(outer)

        let orbFrame = CGRect(x: point.x - 34, y: point.y - 34, width: 68, height: 68)
        let orb = CAGradientLayer()
        orb.frame = orbFrame
        orb.type = .radial
        orb.colors = [
            NSColor.white.withAlphaComponent(0.95).cgColor,
            NSColor(calibratedRed: 0.88, green: 0.91, blue: 1.0, alpha: 0.78).cgColor,
            NSColor(calibratedRed: 0.62, green: 0.48, blue: 1.0, alpha: 0.32).cgColor
        ]
        orb.locations = [0.0, 0.52, 1.0]
        let mask = CAShapeLayer()
        mask.path = CGPath(ellipseIn: orb.bounds, transform: nil)
        orb.mask = mask
        orb.shadowColor = NSColor.white.cgColor
        orb.shadowOpacity = 0.7
        orb.shadowRadius = 12
        orb.shadowOffset = .zero
        rootLayer.addSublayer(orb)

        let spec = CAShapeLayer()
        spec.path = CGPath(ellipseIn: CGRect(x: point.x - 15, y: point.y + 11, width: 20, height: 12), transform: nil)
        spec.fillColor = NSColor.white.withAlphaComponent(0.72).cgColor
        rootLayer.addSublayer(spec)
    }

    private func renderRotatingCompass(in rootLayer: CALayer, at point: CGPoint) {
        let elapsed = CGFloat(CACurrentMediaTime() - startedAt)
        let radius: CGFloat = 92
        let ringFrame = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)

        let outer = CAShapeLayer()
        outer.path = CGPath(ellipseIn: ringFrame, transform: nil)
        outer.fillColor = nil
        outer.strokeColor = cyan.withAlphaComponent(0.34).cgColor
        outer.lineWidth = 1.2
        outer.lineDashPattern = [18, 18]
        outer.lineDashPhase = -elapsed * 8
        outer.shadowColor = cyan.cgColor
        outer.shadowOpacity = 0.72
        outer.shadowRadius = 12
        outer.shadowOffset = .zero
        rootLayer.addSublayer(outer)

        let inner = CAShapeLayer()
        inner.path = CGPath(ellipseIn: ringFrame.insetBy(dx: 16, dy: 16), transform: nil)
        inner.fillColor = nil
        inner.strokeColor = violet.withAlphaComponent(0.26).cgColor
        inner.lineWidth = 1
        inner.lineDashPattern = [10, 14]
        inner.lineDashPhase = elapsed * 6
        inner.shadowColor = violet.cgColor
        inner.shadowOpacity = 0.42
        inner.shadowRadius = 10
        inner.shadowOffset = .zero
        rootLayer.addSublayer(inner)

        for index in 0..<16 {
            let angle = elapsed * 0.12 + CGFloat(index) * CGFloat.pi / 8
            let start = CGPoint(x: point.x + cos(angle) * 76, y: point.y + sin(angle) * 76)
            let end = CGPoint(x: point.x + cos(angle) * 100, y: point.y + sin(angle) * 100)
            let path = CGMutablePath()
            path.move(to: start)
            path.addLine(to: end)

            let tick = CAShapeLayer()
            tick.path = path
            tick.fillColor = nil
            tick.strokeColor = (index.isMultiple(of: 4) ? pearl : cyan).withAlphaComponent(index.isMultiple(of: 4) ? 0.68 : 0.30).cgColor
            tick.lineWidth = index.isMultiple(of: 4) ? 1.8 : 1.0
            tick.lineCap = .round
            tick.shadowColor = cyan.cgColor
            tick.shadowOpacity = index.isMultiple(of: 4) ? 0.74 : 0.32
            tick.shadowRadius = index.isMultiple(of: 4) ? 10 : 5
            tick.shadowOffset = .zero
            rootLayer.addSublayer(tick)
        }
    }

    private func renderLayeredRay(
        in rootLayer: CALayer,
        path: CGPath,
        color: NSColor,
        confidence: Double,
        baseWidth: CGFloat,
        isLatched: Bool,
        index: Int,
        elapsed: CFTimeInterval,
        speed: Double
    ) {
        let alphaBoost = isLatched ? 1.0 : 0.46
        let widthBoost: CGFloat = isLatched ? 1.24 : 0.76
        let safeSpeed = max(0.18, min(1.2, speed * 0.45))
        let flowPhase = CGFloat(elapsed * safeSpeed * 34.0) + CGFloat(index) * 19.0
        let wide = CAShapeLayer()
        wide.path = path
        wide.fillColor = nil
        wide.strokeColor = color.withAlphaComponent((0.12 + confidence * 0.18) * alphaBoost).cgColor
        wide.lineWidth = max(8, baseWidth * CGFloat(4.8 + confidence * 1.5) * widthBoost)
        wide.lineCap = .round
        wide.lineJoin = .round
        wide.shadowColor = color.cgColor
        wide.shadowOpacity = isLatched ? 0.86 : 0.36
        wide.shadowRadius = isLatched ? 30 : 14
        wide.shadowOffset = .zero
        rootLayer.addSublayer(wide)

        let mid = CAShapeLayer()
        mid.path = path
        mid.fillColor = nil
        mid.strokeColor = color.withAlphaComponent((0.50 + confidence * 0.30) * alphaBoost).cgColor
        mid.lineWidth = max(2.2, baseWidth * CGFloat(1.2 + confidence * 0.65) * widthBoost)
        mid.lineCap = .round
        mid.lineJoin = .round
        mid.shadowColor = color.cgColor
        mid.shadowOpacity = isLatched ? 0.95 : 0.45
        mid.shadowRadius = isLatched ? 13 : 6
        mid.shadowOffset = .zero
        rootLayer.addSublayer(mid)

        let core = CAShapeLayer()
        core.path = path
        core.fillColor = nil
        core.strokeColor = NSColor.white.withAlphaComponent((0.50 + confidence * 0.34) * (isLatched ? 1.0 : 0.36)).cgColor
        core.lineWidth = max(0.8, baseWidth * (isLatched ? 0.52 : 0.28))
        core.lineCap = .round
        core.lineJoin = .round
        rootLayer.addSublayer(core)

        let comet = CAShapeLayer()
        comet.path = path
        comet.fillColor = nil
        comet.strokeColor = NSColor.white.withAlphaComponent(isLatched ? 0.92 : 0.54).cgColor
        comet.lineWidth = max(1.2, baseWidth * (isLatched ? 0.86 : 0.48))
        comet.lineCap = .round
        comet.lineJoin = .round
        comet.shadowColor = color.cgColor
        comet.shadowOpacity = isLatched ? 1.0 : 0.58
        comet.shadowRadius = isLatched ? 18 : 10
        comet.shadowOffset = .zero
        comet.lineDashPattern = isLatched ? [36, 86] : [24, 110]
        comet.lineDashPhase = -flowPhase
        rootLayer.addSublayer(comet)

        let wake = CAShapeLayer()
        wake.path = path
        wake.fillColor = nil
        wake.strokeColor = color.withAlphaComponent(isLatched ? 0.46 : 0.22).cgColor
        wake.lineWidth = max(5, baseWidth * (isLatched ? 2.8 : 1.8))
        wake.lineCap = .round
        wake.lineJoin = .round
        wake.shadowColor = color.cgColor
        wake.shadowOpacity = isLatched ? 0.76 : 0.32
        wake.shadowRadius = isLatched ? 24 : 12
        wake.shadowOffset = .zero
        wake.lineDashPattern = isLatched ? [64, 58] : [48, 82]
        wake.lineDashPhase = -flowPhase + 18
        rootLayer.addSublayer(wake)
    }

    private func renderTargetNode(in rootLayer: CALayer, at point: CGPoint, confidence: Double, color: NSColor, source: TargetSource, isLatched: Bool) {
        let radius = CGFloat(10 + confidence * 10) + (isLatched ? 7 : 0)
        let frame = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let aura = CAShapeLayer()
        aura.path = CGPath(ellipseIn: frame.insetBy(dx: isLatched ? -14 : -7, dy: isLatched ? -14 : -7), transform: nil)
        aura.fillColor = color.withAlphaComponent(isLatched ? 0.18 : (source == .accessibility ? 0.12 : 0.07)).cgColor
        aura.shadowColor = color.cgColor
        aura.shadowOpacity = isLatched ? 0.95 : 0.62
        aura.shadowRadius = isLatched ? 26 : 17
        aura.shadowOffset = .zero
        rootLayer.addSublayer(aura)

        let node = CAShapeLayer()
        node.path = CGPath(ellipseIn: frame, transform: nil)
        node.fillColor = NSColor.clear.cgColor
        node.strokeColor = (isLatched ? pearl : color).withAlphaComponent(0.96).cgColor
        node.lineWidth = isLatched ? 3.2 : 2.2
        node.shadowColor = color.cgColor
        node.shadowOpacity = 0.9
        node.shadowRadius = isLatched ? 22 : 14
        node.shadowOffset = .zero
        rootLayer.addSublayer(node)

        let inner = CAShapeLayer()
        let innerRadius = max(3, radius * 0.34)
        inner.path = CGPath(ellipseIn: CGRect(x: point.x - innerRadius, y: point.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2), transform: nil)
        inner.fillColor = NSColor.white.withAlphaComponent(isLatched ? 0.92 : (source == .accessibility ? 0.76 : 0.34)).cgColor
        rootLayer.addSublayer(inner)

        if isLatched {
            renderLatchedHalo(in: rootLayer, at: point, radius: radius + 18, color: color)
        }

        renderRadialTicks(in: rootLayer, at: point, radius: radius + 8, color: color, count: isLatched ? 8 : (source == .accessibility ? 4 : 3))
    }

    private func renderRadialTicks(in rootLayer: CALayer, at point: CGPoint, radius: CGFloat, color: NSColor, count: Int) {
        guard count > 0 else { return }
        for index in 0..<count {
            let angle = (CGFloat(index) / CGFloat(count)) * CGFloat.pi * 2
            let start = CGPoint(x: point.x + cos(angle) * (radius + 2), y: point.y + sin(angle) * (radius + 2))
            let end = CGPoint(x: point.x + cos(angle) * (radius + 8), y: point.y + sin(angle) * (radius + 8))
            let path = CGMutablePath()
            path.move(to: start)
            path.addLine(to: end)

            let tick = CAShapeLayer()
            tick.path = path
            tick.strokeColor = color.withAlphaComponent(0.55).cgColor
            tick.lineWidth = 1.5
            tick.lineCap = .round
            rootLayer.addSublayer(tick)
        }
    }

    private func renderLatchedHalo(in rootLayer: CALayer, at point: CGPoint, radius: CGFloat, color: NSColor) {
        let haloPath = CGPath(
            ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2),
            transform: nil
        )

        let halo = CAShapeLayer()
        halo.path = haloPath
        halo.fillColor = nil
        halo.strokeColor = pearl.withAlphaComponent(0.72).cgColor
        halo.lineWidth = 1.4
        halo.lineDashPattern = [8, 8]
        halo.shadowColor = color.cgColor
        halo.shadowOpacity = 0.78
        halo.shadowRadius = 14
        halo.shadowOffset = .zero
        rootLayer.addSublayer(halo)
    }

    private func renderLatchedTargetPopup(
        in rootLayer: CALayer,
        target: AXTargetSnapshot,
        ranked: RankedTarget,
        frame: CGRect,
        color: NSColor
    ) {
        let title = displayName(for: target)
        let action = actionName(for: target)
        let confidence = Int(max(0, min(1, ranked.confidence)) * 100)
        let endpoint = CGPoint(x: target.frame.midX, y: target.frame.midY)

        let pointerPath = CGMutablePath()
        pointerPath.move(to: endpoint)
        let attach = CGPoint(
            x: max(frame.minX + 18, min(endpoint.x, frame.maxX - 18)),
            y: frame.midY > endpoint.y ? frame.minY + 8 : frame.maxY - 8
        )
        pointerPath.addLine(to: attach)

        let leaderGlow = CAShapeLayer()
        leaderGlow.path = pointerPath
        leaderGlow.fillColor = nil
        leaderGlow.strokeColor = color.withAlphaComponent(0.38).cgColor
        leaderGlow.lineWidth = 7
        leaderGlow.lineCap = .round
        leaderGlow.shadowColor = color.cgColor
        leaderGlow.shadowOpacity = 0.58
        leaderGlow.shadowRadius = 10
        leaderGlow.shadowOffset = .zero
        rootLayer.addSublayer(leaderGlow)

        let leader = CAShapeLayer()
        leader.path = pointerPath
        leader.fillColor = nil
        leader.strokeColor = pearl.withAlphaComponent(0.82).cgColor
        leader.lineWidth = 1.15
        leader.lineCap = .round
        rootLayer.addSublayer(leader)

        let panel = CAGradientLayer()
        panel.frame = frame
        panel.cornerRadius = 15
        panel.colors = [
            NSColor(calibratedRed: 0.82, green: 0.91, blue: 1.0, alpha: 0.24).cgColor,
            NSColor(calibratedRed: 0.22, green: 0.30, blue: 0.46, alpha: 0.38).cgColor,
            NSColor(calibratedRed: 0.04, green: 0.07, blue: 0.13, alpha: 0.56).cgColor
        ]
        panel.locations = [0.0, 0.46, 1.0]
        panel.startPoint = CGPoint(x: 0, y: 1)
        panel.endPoint = CGPoint(x: 1, y: 0)
        panel.borderColor = NSColor.white.withAlphaComponent(0.42).cgColor
        panel.borderWidth = 1.2
        panel.shadowColor = color.cgColor
        panel.shadowOpacity = 0.62
        panel.shadowRadius = 26
        panel.shadowOffset = .zero
        rootLayer.addSublayer(panel)

        let sourceDot = glowCircle(
            frame: CGRect(x: frame.minX + 15, y: frame.maxY - 31, width: 11, height: 11),
            fill: color.withAlphaComponent(0.92),
            stroke: pearl.withAlphaComponent(0.7),
            shadow: color,
            lineWidth: 0.8
        )
        rootLayer.addSublayer(sourceDot)

        addText(
            title,
            to: rootLayer,
            frame: CGRect(x: frame.minX + 36, y: frame.maxY - 34, width: frame.width - 50, height: 18),
            size: 13.5,
            weight: .semibold,
            color: NSColor.white.withAlphaComponent(0.96)
        )
        addText(
            "\(action)  -  \(confidence)% lock",
            to: rootLayer,
            frame: CGRect(x: frame.minX + 36, y: frame.minY + 10, width: frame.width - 50, height: 15),
            size: 10.5,
            weight: .regular,
            color: pearl.withAlphaComponent(0.78)
        )
    }

    private func renderLabelChip(in rootLayer: CALayer, text: String, frame: CGRect, color: NSColor) {
        let panel = CAGradientLayer()
        panel.frame = frame
        panel.cornerRadius = 12.5
        panel.colors = [
            NSColor(calibratedRed: 0.20, green: 0.28, blue: 0.40, alpha: 0.80).cgColor,
            NSColor(calibratedRed: 0.10, green: 0.16, blue: 0.24, alpha: 0.80).cgColor
        ]
        panel.startPoint = CGPoint(x: 0, y: 1)
        panel.endPoint = CGPoint(x: 1, y: 0)
        panel.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        panel.borderWidth = 1
        panel.shadowColor = color.cgColor
        panel.shadowOpacity = 0.42
        panel.shadowRadius = 16
        panel.shadowOffset = .zero
        rootLayer.addSublayer(panel)

        let label = CATextLayer()
        label.string = text
        label.fontSize = 11.5
        label.foregroundColor = NSColor.white.withAlphaComponent(0.94).cgColor
        label.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        label.truncationMode = .end
        label.frame = CGRect(x: frame.minX + 12, y: frame.minY + 5, width: frame.width - 20, height: 15)
        rootLayer.addSublayer(label)
    }

    private func renderStatusHUD(in rootLayer: CALayer, near point: CGPoint, title: String, detail: String) {
        let frame = CGRect(x: point.x + 28, y: point.y + 24, width: 430, height: 76)
        let panel = CAGradientLayer()
        panel.frame = frame
        panel.cornerRadius = 16
        panel.colors = [
            NSColor.white.withAlphaComponent(0.22).cgColor,
            NSColor(calibratedRed: 0.12, green: 0.18, blue: 0.28, alpha: 0.58).cgColor,
            NSColor(calibratedRed: 0.02, green: 0.04, blue: 0.08, alpha: 0.62).cgColor
        ]
        panel.locations = [0.0, 0.46, 1.0]
        panel.startPoint = CGPoint(x: 0, y: 1)
        panel.endPoint = CGPoint(x: 1, y: 0)
        panel.borderColor = NSColor.white.withAlphaComponent(0.34).cgColor
        panel.borderWidth = 1
        panel.shadowColor = cyan.cgColor
        panel.shadowOpacity = 0.32
        panel.shadowRadius = 24
        panel.shadowOffset = .zero
        rootLayer.addSublayer(panel)

        let titleLayer = CATextLayer()
        titleLayer.string = title
        titleLayer.fontSize = 13
        titleLayer.foregroundColor = NSColor.white.cgColor
        titleLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        titleLayer.frame = CGRect(x: frame.minX + 14, y: frame.minY + 48, width: 390, height: 18)
        rootLayer.addSublayer(titleLayer)

        let detailLayer = CATextLayer()
        detailLayer.string = detail
        detailLayer.fontSize = 10
        detailLayer.foregroundColor = NSColor(calibratedWhite: 0.86, alpha: 0.82).cgColor
        detailLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        detailLayer.isWrapped = true
        detailLayer.truncationMode = .end
        detailLayer.frame = CGRect(x: frame.minX + 14, y: frame.minY + 12, width: 395, height: 34)
        rootLayer.addSublayer(detailLayer)
    }

    private func renderAuphenCapsule(in rootLayer: CALayer, near point: CGPoint) {
        let frame = capsuleFrame(near: point, in: rootLayer.bounds)

        let capsule = CAGradientLayer()
        capsule.frame = frame
        capsule.cornerRadius = 21
        capsule.colors = [
            NSColor.white.withAlphaComponent(0.30).cgColor,
            NSColor(calibratedRed: 0.20, green: 0.28, blue: 0.42, alpha: 0.44).cgColor,
            NSColor(calibratedRed: 0.05, green: 0.08, blue: 0.14, alpha: 0.58).cgColor
        ]
        capsule.locations = [0.0, 0.42, 1.0]
        capsule.startPoint = CGPoint(x: 0, y: 0)
        capsule.endPoint = CGPoint(x: 1, y: 1)
        capsule.borderColor = NSColor.white.withAlphaComponent(0.46).cgColor
        capsule.borderWidth = 1
        capsule.shadowColor = electricBlue.cgColor
        capsule.shadowOpacity = 0.46
        capsule.shadowRadius = 30
        capsule.shadowOffset = .zero
        rootLayer.addSublayer(capsule)

        let logoFrame = CGRect(x: frame.minX + 18, y: frame.midY - 18, width: 36, height: 36)
        if let logo = BrandAssets.logoImage(preferredSize: 64) {
            let logoLayer = CALayer()
            logoLayer.frame = logoFrame
            var proposedRect = CGRect(origin: .zero, size: logo.size)
            logoLayer.contents = logo.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
            logoLayer.contentsGravity = .resizeAspect
            logoLayer.opacity = 0.92
            logoLayer.shadowColor = electricBlue.cgColor
            logoLayer.shadowOpacity = 0.36
            logoLayer.shadowRadius = 10
            logoLayer.shadowOffset = .zero
            rootLayer.addSublayer(logoLayer)
        } else {
            let dotFrame = CGRect(x: frame.minX + 24, y: frame.midY - 6, width: 12, height: 12)
            let dot = glowCircle(frame: dotFrame, fill: pearl.withAlphaComponent(0.86), stroke: electricBlue, shadow: electricBlue, lineWidth: 0)
            rootLayer.addSublayer(dot)
        }

        addText("Auphen", to: rootLayer, frame: CGRect(x: frame.minX + 64, y: frame.minY + 24, width: 116, height: 28), size: 20, weight: .medium, color: NSColor.white.withAlphaComponent(0.96))

        addCapsuleIcon(to: rootLayer, center: CGPoint(x: frame.maxX - 142, y: frame.midY), variant: 0)
        addCapsuleIcon(to: rootLayer, center: CGPoint(x: frame.maxX - 92, y: frame.midY), variant: 1)
        addCloseGlyph(to: rootLayer, center: CGPoint(x: frame.maxX - 36, y: frame.midY))
    }

    private func renderMetricsHUD(
        in rootLayer: CALayer,
        near point: CGPoint,
        rankedTargets: [RankedTarget],
        targetsByID: [String: AXTarget],
        interactionTiming: InteractionTiming
    ) {
        let best = rankedTargets.first
        let target = best.flatMap { targetsByID[$0.targetID] }
        let source = target?.snapshot.source ?? .accessibility
        let targetTitle = target.map { displayName(for: $0.snapshot) } ?? interactionTiming.targetTitle ?? "No target"
        let latchTitle = interactionTiming.isLatched ? "Latched" : String(format: "Latch %.1fs", interactionTiming.latchRemaining)
        let clickTitle = interactionTiming.isClicking ? "Clicking" : String(format: "Auto-click %.1fs", interactionTiming.clickRemaining)
        let actionTitle = interactionTiming.statusText ?? "Action"
        let frame = metricsFrame(near: point, in: rootLayer.bounds)

        let panel = CAGradientLayer()
        panel.frame = frame
        panel.cornerRadius = 18
        panel.colors = [
            NSColor.white.withAlphaComponent(0.26).cgColor,
            NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.34, alpha: 0.48).cgColor,
            NSColor(calibratedRed: 0.04, green: 0.06, blue: 0.12, alpha: 0.62).cgColor
        ]
        panel.locations = [0.0, 0.48, 1.0]
        panel.startPoint = CGPoint(x: 0.15, y: 1)
        panel.endPoint = CGPoint(x: 1, y: 0)
        panel.borderColor = NSColor.white.withAlphaComponent(0.38).cgColor
        panel.borderWidth = 1
        panel.shadowColor = electricBlue.cgColor
        panel.shadowOpacity = 0.42
        panel.shadowRadius = 28
        panel.shadowOffset = .zero
        rootLayer.addSublayer(panel)

        addText("Selected", to: rootLayer, frame: CGRect(x: frame.minX + 22, y: frame.maxY - 34, width: 92, height: 16), size: 11, weight: .medium, color: pearl.withAlphaComponent(0.76))
        addText(targetTitle, to: rootLayer, frame: CGRect(x: frame.minX + 22, y: frame.maxY - 61, width: frame.width - 44, height: 25), size: 18, weight: .semibold, color: NSColor.white.withAlphaComponent(0.97))

        let divider = CAShapeLayer()
        let dividerPath = CGMutablePath()
        dividerPath.move(to: CGPoint(x: frame.minX + 20, y: frame.maxY - 74))
        dividerPath.addLine(to: CGPoint(x: frame.maxX - 20, y: frame.maxY - 74))
        divider.path = dividerPath
        divider.strokeColor = NSColor.white.withAlphaComponent(0.16).cgColor
        divider.lineWidth = 1
        rootLayer.addSublayer(divider)

        addMetricRowIcon(to: rootLayer, center: CGPoint(x: frame.minX + 34, y: frame.maxY - 102), kind: .lock)
        addText(latchTitle, to: rootLayer, frame: CGRect(x: frame.minX + 58, y: frame.maxY - 111, width: 150, height: 20), size: 16, weight: .regular, color: NSColor.white.withAlphaComponent(0.96))
        renderProgressBar(
            in: rootLayer,
            frame: CGRect(x: frame.minX + 58, y: frame.maxY - 132, width: 216, height: 8),
            progress: CGFloat(max(0.04, interactionTiming.latchProgress)),
            fillColor: interactionTiming.isLatched ? pearl : electricBlue
        )

        addMetricRowIcon(to: rootLayer, center: CGPoint(x: frame.minX + 34, y: frame.maxY - 158), kind: .predict)
        addText(
            interactionTiming.prompt ?? clickTitle,
            to: rootLayer,
            frame: CGRect(x: frame.minX + 58, y: frame.maxY - 167, width: 240, height: 20),
            size: interactionTiming.prompt == nil ? 16 : 14,
            weight: .regular,
            color: NSColor.white.withAlphaComponent(0.94)
        )
        renderProgressBar(
            in: rootLayer,
            frame: CGRect(x: frame.minX + 58, y: frame.maxY - 188, width: 216, height: 8),
            progress: CGFloat(max(0.04, interactionTiming.clickProgress)),
            fillColor: cyan
        )

        addMetricRowIcon(to: rootLayer, center: CGPoint(x: frame.maxX - 88, y: frame.maxY - 46), kind: .action)
        addText(actionTitle, to: rootLayer, frame: CGRect(x: frame.maxX - 64, y: frame.maxY - 56, width: 48, height: 20), size: 12, weight: .regular, color: NSColor.white.withAlphaComponent(0.84))
        renderActionDots(in: rootLayer, origin: CGPoint(x: frame.maxX - 84, y: frame.minY + 21), active: source)
    }

    private enum MetricIconKind {
        case lock
        case predict
        case action
    }

    private func addText(
        _ text: String,
        to rootLayer: CALayer,
        frame: CGRect,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) {
        let layer = CATextLayer()
        layer.string = text
        layer.font = NSFont.systemFont(ofSize: size, weight: weight)
        layer.fontSize = size
        layer.foregroundColor = color.cgColor
        layer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        layer.truncationMode = .end
        layer.frame = frame
        rootLayer.addSublayer(layer)
    }

    private func addCapsuleIcon(to rootLayer: CALayer, center: CGPoint, variant: Int) {
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: CGRect(x: center.x - 12, y: center.y - 12, width: 24, height: 24), transform: nil)
        ring.fillColor = NSColor.white.withAlphaComponent(0.035).cgColor
        ring.strokeColor = pearl.withAlphaComponent(0.62).cgColor
        ring.lineWidth = 1.4
        ring.shadowColor = electricBlue.cgColor
        ring.shadowOpacity = 0.28
        ring.shadowRadius = 8
        ring.shadowOffset = .zero
        rootLayer.addSublayer(ring)

        let path = CGMutablePath()
        if variant == 0 {
            for index in 0..<6 {
                let angle = CGFloat(index) * CGFloat.pi / 3
                path.move(to: CGPoint(x: center.x + cos(angle) * 4, y: center.y + sin(angle) * 4))
                path.addLine(to: CGPoint(x: center.x + cos(angle) * 8, y: center.y + sin(angle) * 8))
            }
            path.addEllipse(in: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8))
        } else {
            path.addEllipse(in: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
            path.move(to: CGPoint(x: center.x, y: center.y - 8))
            path.addLine(to: CGPoint(x: center.x, y: center.y - 5))
            path.move(to: CGPoint(x: center.x, y: center.y + 5))
            path.addLine(to: CGPoint(x: center.x, y: center.y + 8))
            path.move(to: CGPoint(x: center.x - 8, y: center.y))
            path.addLine(to: CGPoint(x: center.x - 5, y: center.y))
            path.move(to: CGPoint(x: center.x + 5, y: center.y))
            path.addLine(to: CGPoint(x: center.x + 8, y: center.y))
        }

        let glyph = CAShapeLayer()
        glyph.path = path
        glyph.fillColor = nil
        glyph.strokeColor = NSColor.white.withAlphaComponent(0.82).cgColor
        glyph.lineWidth = 1.25
        glyph.lineCap = .round
        glyph.lineJoin = .round
        rootLayer.addSublayer(glyph)
    }

    private func addCloseGlyph(to rootLayer: CALayer, center: CGPoint) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: center.x - 5, y: center.y - 5))
        path.addLine(to: CGPoint(x: center.x + 5, y: center.y + 5))
        path.move(to: CGPoint(x: center.x - 5, y: center.y + 5))
        path.addLine(to: CGPoint(x: center.x + 5, y: center.y - 5))

        let layer = CAShapeLayer()
        layer.path = path
        layer.strokeColor = NSColor.white.withAlphaComponent(0.82).cgColor
        layer.lineWidth = 1.7
        layer.lineCap = .round
        rootLayer.addSublayer(layer)
    }

    private func addMetricRowIcon(to rootLayer: CALayer, center: CGPoint, kind: MetricIconKind) {
        let iconFrame = CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20)
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: iconFrame, transform: nil)
        ring.fillColor = NSColor.white.withAlphaComponent(0.025).cgColor
        ring.strokeColor = pearl.withAlphaComponent(0.64).cgColor
        ring.lineWidth = 1.2
        rootLayer.addSublayer(ring)

        let path = CGMutablePath()
        switch kind {
        case .lock:
            path.addRoundedRect(in: CGRect(x: center.x - 5, y: center.y - 6, width: 10, height: 9), cornerWidth: 2, cornerHeight: 2)
            path.move(to: CGPoint(x: center.x - 4, y: center.y + 2))
            path.addCurve(to: CGPoint(x: center.x + 4, y: center.y + 2), control1: CGPoint(x: center.x - 4, y: center.y + 8), control2: CGPoint(x: center.x + 4, y: center.y + 8))
        case .predict:
            path.addRoundedRect(in: CGRect(x: center.x - 6, y: center.y - 5, width: 12, height: 10), cornerWidth: 2, cornerHeight: 2)
            path.move(to: CGPoint(x: center.x - 2, y: center.y - 5))
            path.addLine(to: CGPoint(x: center.x - 5, y: center.y - 9))
        case .action:
            path.addEllipse(in: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))
            path.move(to: CGPoint(x: center.x, y: center.y - 2))
            path.addLine(to: CGPoint(x: center.x, y: center.y + 4))
        }

        let glyph = CAShapeLayer()
        glyph.path = path
        glyph.fillColor = nil
        glyph.strokeColor = NSColor.white.withAlphaComponent(0.78).cgColor
        glyph.lineWidth = 1.25
        glyph.lineCap = .round
        glyph.lineJoin = .round
        rootLayer.addSublayer(glyph)
    }

    private func renderProgressBar(in rootLayer: CALayer, frame: CGRect, progress: CGFloat, fillColor: NSColor? = nil) {
        let primary = fillColor ?? electricBlue
        let track = CALayer()
        track.frame = frame
        track.cornerRadius = frame.height / 2
        track.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        track.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        track.borderWidth = 0.5
        rootLayer.addSublayer(track)

        let fill = CAGradientLayer()
        fill.frame = CGRect(x: frame.minX, y: frame.minY, width: max(frame.height, frame.width * progress), height: frame.height)
        fill.cornerRadius = frame.height / 2
        fill.colors = [
            primary.withAlphaComponent(0.96).cgColor,
            cyan.withAlphaComponent(0.98).cgColor,
            pearl.withAlphaComponent(0.86).cgColor
        ]
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.shadowColor = primary.cgColor
        fill.shadowOpacity = 0.72
        fill.shadowRadius = 7
        fill.shadowOffset = .zero
        rootLayer.addSublayer(fill)
    }

    private func renderWaveform(in rootLayer: CALayer, frame: CGRect, color: NSColor) {
        let path = CGMutablePath()
        let segments = 42
        for index in 0...segments {
            let t = CGFloat(index) / CGFloat(segments)
            let x = frame.minX + frame.width * t
            let y = frame.midY + sin(t * CGFloat.pi * 6.0) * 4.0 + sin(t * CGFloat.pi * 2.0) * 2.0
            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }

        let glow = CAShapeLayer()
        glow.path = path
        glow.fillColor = nil
        glow.strokeColor = color.withAlphaComponent(0.22).cgColor
        glow.lineWidth = 6
        glow.lineCap = .round
        glow.lineJoin = .round
        glow.shadowColor = color.cgColor
        glow.shadowOpacity = 0.65
        glow.shadowRadius = 8
        glow.shadowOffset = .zero
        rootLayer.addSublayer(glow)

        let line = CAShapeLayer()
        line.path = path
        line.fillColor = nil
        line.strokeColor = color.withAlphaComponent(0.92).cgColor
        line.lineWidth = 1.7
        line.lineCap = .round
        line.lineJoin = .round
        rootLayer.addSublayer(line)
    }

    private func renderActionDots(in rootLayer: CALayer, origin: CGPoint, active: TargetSource) {
        let colors = [color(for: active), electricBlue.withAlphaComponent(0.42), pearl.withAlphaComponent(0.30)]
        for (index, color) in colors.enumerated() {
            let center = CGPoint(x: origin.x + CGFloat(index * 24), y: origin.y)
            let dot = glowCircle(
                frame: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10),
                fill: color,
                stroke: color.withAlphaComponent(0.5),
                shadow: color,
                lineWidth: 0
            )
            rootLayer.addSublayer(dot)
        }
    }

    private func glowCircle(frame: CGRect, fill: NSColor, stroke: NSColor, shadow: NSColor, lineWidth: CGFloat) -> CAShapeLayer {
        let circle = CAShapeLayer()
        circle.path = CGPath(ellipseIn: frame, transform: nil)
        circle.fillColor = fill.cgColor
        circle.strokeColor = stroke.cgColor
        circle.lineWidth = lineWidth
        circle.shadowColor = shadow.cgColor
        circle.shadowOpacity = 0.9
        circle.shadowRadius = 9
        circle.shadowOffset = .zero
        return circle
    }

    private func shouldShowLabel(for snapshot: AXTargetSnapshot, ranked: RankedTarget, index: Int) -> Bool {
        if snapshot.source == .learned { return index < 3 }
        return index == 0 || ranked.confidence > 0.84
    }

    private func chipSize(for title: String) -> CGSize {
        CGSize(width: min(270, max(70, CGFloat(title.count) * 6.7 + 24)), height: 25)
    }

    private func cardSize(for target: AXTargetSnapshot) -> CGSize {
        let longest = max(displayName(for: target).count, actionName(for: target).count)
        return CGSize(width: min(CGFloat(longest) * 7.2 + 76, 320), height: 58)
    }

    private func actionName(for target: AXTargetSnapshot) -> String {
        target.source == .accessibility ? "AX activate" : "coordinate click"
    }

    private func capsuleFrame(near point: CGPoint, in bounds: CGRect) -> CGRect {
        clampedFrame(CGRect(x: point.x - 540, y: point.y + 168, width: 392, height: 76), in: bounds, margin: 28)
    }

    private func metricsFrame(near point: CGPoint, in bounds: CGRect) -> CGRect {
        clampedFrame(CGRect(x: point.x + 12, y: point.y - 342, width: 318, height: 220), in: bounds, margin: 28)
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

    private func spiralPath(from start: CGPoint, to end: CGPoint, index: Int, elapsed: CFTimeInterval, speed: Double) -> CGPath {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = max(hypot(dx, dy), 1)
        let normal = CGPoint(x: -dy / distance, y: dx / distance)
        let tangent = CGPoint(x: dx / distance, y: dy / distance)
        let safeSpeed = max(0.18, min(1.2, speed * 0.45))
        let phase = CGFloat(elapsed * safeSpeed * 0.44) + CGFloat(index) * 0.72
        let handedness: CGFloat = index.isMultiple(of: 2) ? 1 : -1
        let spiralAmount = min(max(distance * 0.18, 44), 210)
        let breathing = 0.82 + 0.18 * sin(phase * 0.9)
        let twistA = sin(phase) * handedness
        let endpointLane = sin(CGFloat(index) * 1.73) * handedness

        let control1 = CGPoint(
            x: start.x + tangent.x * distance * 0.30 + normal.x * spiralAmount * breathing * twistA,
            y: start.y + tangent.y * distance * 0.30 + normal.y * spiralAmount * breathing * twistA
        )
        // Keep the endpoint tangent stable so the ray glides into the target instead of twitching.
        let control2 = CGPoint(
            x: end.x - tangent.x * distance * 0.28 + normal.x * spiralAmount * 0.16 * endpointLane,
            y: end.y - tangent.y * distance * 0.28 + normal.y * spiralAmount * 0.16 * endpointLane
        )

        let path = CGMutablePath()
        path.move(to: start)
        path.addCurve(to: end, control1: control1, control2: control2)
        return path
    }

    private func rayColor(
        for snapshot: AXTargetSnapshot,
        targetCenter: CGPoint,
        cursorPosition: CGPoint,
        confidence: Double
    ) -> NSColor {
        let sourceColor = color(for: snapshot, confidence: confidence)
        guard snapshot.source == .accessibility else { return sourceColor }

        if targetCenter.x > cursorPosition.x + 48 {
            return blend(sourceColor, violet, amount: 0.62)
        }
        if targetCenter.x < cursorPosition.x - 48 {
            return blend(sourceColor, cyan, amount: 0.74)
        }
        return blend(sourceColor, electricBlue, amount: 0.46)
    }

    private func blend(_ lhs: NSColor, _ rhs: NSColor, amount: CGFloat) -> NSColor {
        let l = lhs.usingColorSpace(.deviceRGB) ?? lhs
        let r = rhs.usingColorSpace(.deviceRGB) ?? rhs
        let clamped = max(0, min(1, amount))
        return NSColor(
            calibratedRed: l.redComponent * (1 - clamped) + r.redComponent * clamped,
            green: l.greenComponent * (1 - clamped) + r.greenComponent * clamped,
            blue: l.blueComponent * (1 - clamped) + r.blueComponent * clamped,
            alpha: 1
        )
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

    private func color(for snapshot: AXTargetSnapshot, confidence: Double) -> NSColor {
        let base = color(for: snapshot.source)
        if confidence > 0.82 {
            return NSColor(
                calibratedRed: min(base.redComponent + 0.10, 1),
                green: min(base.greenComponent + 0.10, 1),
                blue: min(base.blueComponent + 0.08, 1),
                alpha: 1
            )
        }
        return base
    }

    private func color(for source: TargetSource) -> NSColor {
        switch source {
        case .accessibility:
            return cyan
        case .visual:
            return NSColor(calibratedRed: 0.52, green: 0.94, blue: 0.72, alpha: 1.0)
        case .learned:
            return NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.34, alpha: 1.0)
        }
    }

    private func displayName(for snapshot: AXTargetSnapshot) -> String {
        let prefix: String
        switch snapshot.source {
        case .accessibility:
            prefix = ""
        case .visual:
            prefix = "Visual "
        case .learned:
            prefix = "Learned "
        }

        if let title = snapshot.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty, !title.hasPrefix("AX") {
            return "\(prefix)\(title)"
        }

        switch snapshot.role {
        case "AXButton", "AXToolbarButton":
            return "\(prefix)Button"
        case "AXMenuItem":
            return "\(prefix)Menu Item"
        case "AXTextField", "AXSearchField":
            return "\(prefix)Text Field"
        case "AXLink":
            return "\(prefix)Link"
        case "AXCheckbox":
            return "\(prefix)Checkbox"
        case "AXRadioButton":
            return "\(prefix)Radio"
        case "AXPopUpButton", "AXComboBox":
            return "\(prefix)Menu"
        case "AXCell", "AXRow":
            return "\(prefix)Item"
        case "AXImage":
            return "\(prefix)Icon"
        case "AXStaticText":
            return "\(prefix)Text"
        case "AXWebArea":
            return "\(prefix)Web Area"
        default:
            return "\(prefix)\(snapshot.role.replacingOccurrences(of: "AX", with: ""))"
        }
    }
}

public extension RGBAColor {
    var nsColor: NSColor {
        NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha)
    }
}

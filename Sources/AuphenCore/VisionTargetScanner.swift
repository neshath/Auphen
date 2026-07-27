import Foundation
import AppKit
import CoreGraphics
import Vision

public protocol VisionTargetScanning {
    func scanVisualTargets(maxResults: Int) -> [AXTarget]
}

public final class VisionTargetScanner: VisionTargetScanning {
    private let minimumTextConfidence: Float
    private let minimumTextLength: Int

    public init(minimumTextConfidence: Float = 0.34, minimumTextLength: Int = 2) {
        self.minimumTextConfidence = minimumTextConfidence
        self.minimumTextLength = minimumTextLength
    }

    public func scanVisualTargets(maxResults: Int = 60) -> [AXTarget] {
        guard
            let app = NSWorkspace.shared.frontmostApplication,
            let windowFrame = frontmostWindowFrame(for: app.processIdentifier),
            let image = capture(windowFrame: windowFrame)
        else {
            return []
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.010

        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }

        let appName = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        let observations = (request.results ?? [])
            .compactMap { observation -> (String, Float, CGRect)? in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                let text = normalizedText(candidate.string)
                guard text.count >= minimumTextLength, candidate.confidence >= minimumTextConfidence else { return nil }
                let frame = denormalizeVisionBox(observation.boundingBox, in: windowFrame).insetBy(dx: -8, dy: -5)
                guard frame.width >= 12, frame.height >= 10 else { return nil }
                return (text, candidate.confidence, frame)
            }
            .filter { isUsefulVisualText($0.0) }
            .sorted { lhs, rhs in
                if lhs.1 == rhs.1 {
                    return lhs.2.minY > rhs.2.minY
                }
                return lhs.1 > rhs.1
            }
            .prefix(maxResults)

        return observations.map { text, confidence, frame in
            let role = inferredRole(for: text, frame: frame, in: windowFrame)
            let snapshot = AXTargetSnapshot(
                id: visualID(app: appName, title: text, frame: frame),
                pid: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                frame: frame,
                role: role,
                title: text,
                identifier: "vision.\(slug(text))",
                enabled: true,
                source: .visual,
                confidence: Double(max(0.38, min(0.86, confidence)))
            )
            return AXTarget(snapshot: snapshot, element: nil)
        }
    }

    private func capture(windowFrame: CGRect) -> CGImage? {
        let screenMaxY = NSScreen.screens.map(\.frame.maxY).max() ?? (NSScreen.main?.frame.maxY ?? windowFrame.maxY)
        let globalTopLeftRect = CGRect(
            x: windowFrame.minX,
            y: screenMaxY - windowFrame.maxY,
            width: windowFrame.width,
            height: windowFrame.height
        )

        let center = CGPoint(x: globalTopLeftRect.midX, y: globalTopLeftRect.midY)
        let maxDisplays: UInt32 = 16
        var displayCount: UInt32 = 0
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(maxDisplays))
        guard CGGetActiveDisplayList(maxDisplays, &displays, &displayCount) == .success else { return nil }

        let activeDisplays = displays.prefix(Int(displayCount))
        guard
            let displayID = activeDisplays.first(where: { CGDisplayBounds($0).contains(center) }),
            let displayImage = CGDisplayCreateImage(displayID)
        else {
            return nil
        }

        let displayBounds = CGDisplayBounds(displayID)
        let scaleX = CGFloat(displayImage.width) / max(displayBounds.width, 1)
        let scaleY = CGFloat(displayImage.height) / max(displayBounds.height, 1)
        let localRect = CGRect(
            x: (globalTopLeftRect.minX - displayBounds.minX) * scaleX,
            y: (globalTopLeftRect.minY - displayBounds.minY) * scaleY,
            width: globalTopLeftRect.width * scaleX,
            height: globalTopLeftRect.height * scaleY
        ).intersection(CGRect(x: 0, y: 0, width: displayImage.width, height: displayImage.height))

        guard localRect.width > 1, localRect.height > 1 else { return nil }
        return displayImage.cropping(to: localRect.integral)
    }

    private func frontmostWindowFrame(for pid: pid_t) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfo = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }

        for window in windowInfo {
            guard
                let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                ownerPID == pid,
                let layer = window[kCGWindowLayer as String] as? Int,
                layer == 0,
                let frame = appKitFrame(from: window),
                frame.width > 120,
                frame.height > 120
            else {
                continue
            }

            return frame
        }

        return nil
    }

    private func appKitFrame(from window: [String: Any]) -> CGRect? {
        guard
            let bounds = window[kCGWindowBounds as String] as? [String: Any],
            let x = number(bounds["X"]),
            let y = number(bounds["Y"]),
            let width = number(bounds["Width"]),
            let height = number(bounds["Height"])
        else {
            return nil
        }

        let screenMaxY = NSScreen.screens.map(\.frame.maxY).max() ?? (NSScreen.main?.frame.maxY ?? height)
        return CGRect(x: x, y: screenMaxY - y - height, width: width, height: height)
    }

    private func denormalizeVisionBox(_ boundingBox: CGRect, in windowFrame: CGRect) -> CGRect {
        CGRect(
            x: windowFrame.minX + boundingBox.minX * windowFrame.width,
            y: windowFrame.minY + boundingBox.minY * windowFrame.height,
            width: boundingBox.width * windowFrame.width,
            height: boundingBox.height * windowFrame.height
        )
    }

    private func inferredRole(for text: String, frame: CGRect, in windowFrame: CGRect) -> String {
        let lower = text.lowercased()
        let actionWords = [
            "add", "open", "cancel", "save", "done", "edit", "search", "browse", "next", "back",
            "share", "delete", "remove", "new", "create", "run", "play", "stop", "continue", "close"
        ]

        if actionWords.contains(where: { lower == $0 || lower.hasPrefix("\($0) ") }) {
            return "AXButton"
        }
        if frame.maxY > windowFrame.maxY - 92 {
            return "AXToolbarButton"
        }
        if lower.contains("search") {
            return "AXSearchField"
        }
        return "AXStaticText"
    }

    private func isUsefulVisualText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= minimumTextLength else { return false }
        if trimmed.allSatisfy({ $0.isNumber || $0 == "." || $0 == ":" || $0 == "/" || $0 == "-" }) {
            return false
        }
        if trimmed.count == 2, trimmed.allSatisfy(\.isNumber) {
            return false
        }
        return true
    }

    private func normalizedText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func visualID(app: String, title: String, frame: CGRect) -> String {
        "visual.\(slug(app)).\(slug(title)).\(Int(frame.midX))-\(Int(frame.midY))-\(Int(frame.width))-\(Int(frame.height))"
    }

    private func slug(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        return text
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "-" }
            .reduce("") { $0 + String($1) }
            .replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private func number(_ value: Any?) -> CGFloat? {
        switch value {
        case let value as CGFloat:
            return value
        case let value as Double:
            return CGFloat(value)
        case let value as Int:
            return CGFloat(value)
        case let value as NSNumber:
            return CGFloat(value.doubleValue)
        default:
            return nil
        }
    }
}

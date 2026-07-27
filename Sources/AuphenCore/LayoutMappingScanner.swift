import Foundation
import AppKit
import CoreGraphics

public struct LayoutAtlasTarget: Codable, Hashable, Sendable {
    public let name: String
    public let role: String
    public let normalizedFrame: CGRect
    public let confidence: Double

    public init(name: String, role: String, normalizedFrame: CGRect, confidence: Double) {
        self.name = name
        self.role = role
        self.normalizedFrame = normalizedFrame
        self.confidence = confidence
    }
}

public struct AppLayoutAtlas: Codable, Hashable, Sendable {
    public let appName: String
    public let targets: [LayoutAtlasTarget]

    public init(appName: String, targets: [LayoutAtlasTarget]) {
        self.appName = appName
        self.targets = targets
    }
}

public protocol LayoutAtlasProviding {
    func atlas(for appName: String, bundleIdentifier: String?) -> AppLayoutAtlas
}

public struct HeuristicLayoutAtlasStore: LayoutAtlasProviding {
    public init() {}

    public func atlas(for appName: String, bundleIdentifier: String?) -> AppLayoutAtlas {
        let key = appName.lowercased()
        if key.contains("finder") { return finderAtlas }
        if key.contains("safari") { return safariAtlas }
        if key.contains("xcode") { return xcodeAtlas }
        if key.contains("blender") { return blenderAtlas }
        if key.contains("photoshop") { return photoshopAtlas }
        return genericAtlas(named: appName)
    }

    private var finderAtlas: AppLayoutAtlas {
        AppLayoutAtlas(appName: "Finder", targets: [
            .init(name: "Close", role: "AXButton", normalizedFrame: CGRect(x: 0.018, y: 0.925, width: 0.028, height: 0.055), confidence: 0.64),
            .init(name: "Back", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.27, y: 0.905, width: 0.04, height: 0.07), confidence: 0.62),
            .init(name: "View", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.64, y: 0.90, width: 0.045, height: 0.075), confidence: 0.62),
            .init(name: "Action", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.89, y: 0.90, width: 0.045, height: 0.075), confidence: 0.60),
            .init(name: "Sidebar Item", role: "AXStaticText", normalizedFrame: CGRect(x: 0.06, y: 0.48, width: 0.14, height: 0.07), confidence: 0.42),
            .init(name: "Desktop Icon Column", role: "AXImage", normalizedFrame: CGRect(x: 0.86, y: 0.15, width: 0.09, height: 0.12), confidence: 0.45)
        ])
    }

    private var safariAtlas: AppLayoutAtlas {
        AppLayoutAtlas(appName: "Safari", targets: [
            .init(name: "Back", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.115, y: 0.935, width: 0.028, height: 0.045), confidence: 0.62),
            .init(name: "Address Field", role: "AXSearchField", normalizedFrame: CGRect(x: 0.31, y: 0.925, width: 0.38, height: 0.055), confidence: 0.70),
            .init(name: "New Tab", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.93, y: 0.925, width: 0.028, height: 0.055), confidence: 0.60),
            .init(name: "Page Button", role: "AXButton", normalizedFrame: CGRect(x: 0.43, y: 0.60, width: 0.07, height: 0.08), confidence: 0.44),
            .init(name: "Page Card", role: "AXGroup", normalizedFrame: CGRect(x: 0.20, y: 0.48, width: 0.55, height: 0.18), confidence: 0.34)
        ])
    }

    private var xcodeAtlas: AppLayoutAtlas {
        AppLayoutAtlas(appName: "Xcode", targets: [
            .init(name: "Navigator", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.07, y: 0.925, width: 0.035, height: 0.055), confidence: 0.58),
            .init(name: "Run", role: "AXButton", normalizedFrame: CGRect(x: 0.16, y: 0.925, width: 0.035, height: 0.055), confidence: 0.62),
            .init(name: "Editor Area", role: "AXGroup", normalizedFrame: CGRect(x: 0.52, y: 0.47, width: 0.34, height: 0.35), confidence: 0.32),
            .init(name: "Issue Navigator", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.96, y: 0.925, width: 0.03, height: 0.055), confidence: 0.48)
        ])
    }

    private var blenderAtlas: AppLayoutAtlas {
        AppLayoutAtlas(appName: "Blender", targets: [
            .init(name: "Left Tool", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.02, y: 0.55, width: 0.035, height: 0.08), confidence: 0.58),
            .init(name: "Top Tool", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.38, y: 0.93, width: 0.05, height: 0.055), confidence: 0.52),
            .init(name: "Viewport Gizmo", role: "AXButton", normalizedFrame: CGRect(x: 0.78, y: 0.82, width: 0.08, height: 0.11), confidence: 0.46),
            .init(name: "Outliner", role: "AXGroup", normalizedFrame: CGRect(x: 0.84, y: 0.62, width: 0.13, height: 0.30), confidence: 0.34),
            .init(name: "Timeline", role: "AXGroup", normalizedFrame: CGRect(x: 0.45, y: 0.05, width: 0.50, height: 0.08), confidence: 0.32)
        ])
    }

    private var photoshopAtlas: AppLayoutAtlas {
        AppLayoutAtlas(appName: "Photoshop", targets: [
            .init(name: "Left Tool", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.014, y: 0.58, width: 0.028, height: 0.06), confidence: 0.58),
            .init(name: "Top Option", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.31, y: 0.93, width: 0.08, height: 0.055), confidence: 0.50),
            .init(name: "Right Panel", role: "AXGroup", normalizedFrame: CGRect(x: 0.84, y: 0.52, width: 0.13, height: 0.25), confidence: 0.36),
            .init(name: "Canvas Center", role: "AXGroup", normalizedFrame: CGRect(x: 0.46, y: 0.52, width: 0.18, height: 0.24), confidence: 0.30)
        ])
    }

    private func genericAtlas(named appName: String) -> AppLayoutAtlas {
        AppLayoutAtlas(appName: appName, targets: [
            .init(name: "Close", role: "AXButton", normalizedFrame: CGRect(x: 0.018, y: 0.925, width: 0.028, height: 0.055), confidence: 0.58),
            .init(name: "Toolbar Left", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.12, y: 0.92, width: 0.06, height: 0.065), confidence: 0.48),
            .init(name: "Toolbar Center", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.47, y: 0.92, width: 0.08, height: 0.065), confidence: 0.42),
            .init(name: "Toolbar Right", role: "AXToolbarButton", normalizedFrame: CGRect(x: 0.87, y: 0.92, width: 0.08, height: 0.065), confidence: 0.46)
        ])
    }
}

public protocol LayoutMappingScanning {
    func scanPredictedTargets() -> [AXTarget]
}

public final class LayoutMappingScanner: LayoutMappingScanning {
    private let atlasStore: LayoutAtlasProviding

    public init(atlasStore: LayoutAtlasProviding = HeuristicLayoutAtlasStore()) {
        self.atlasStore = atlasStore
    }

    public func scanPredictedTargets() -> [AXTarget] {
        guard
            let app = NSWorkspace.shared.frontmostApplication,
            let windowFrame = frontmostWindowFrame(for: app.processIdentifier)
        else {
            return []
        }

        let appName = app.localizedName ?? app.bundleIdentifier ?? "Unknown"
        let atlas = atlasStore.atlas(for: appName, bundleIdentifier: app.bundleIdentifier)

        return atlas.targets.map { target in
            let frame = denormalize(target.normalizedFrame, in: windowFrame)
            let snapshot = AXTargetSnapshot(
                id: predictedID(app: appName, name: target.name, frame: frame),
                pid: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                frame: frame,
                role: target.role,
                title: target.name,
                identifier: "layout.\(target.name.lowercased().replacingOccurrences(of: " ", with: "-"))",
                enabled: true,
                source: .predicted,
                confidence: target.confidence
            )
            return AXTarget(snapshot: snapshot, element: nil)
        }
    }

    private func denormalize(_ normalized: CGRect, in frame: CGRect) -> CGRect {
        CGRect(
            x: frame.minX + (normalized.minX * frame.width),
            y: frame.minY + (normalized.minY * frame.height),
            width: normalized.width * frame.width,
            height: normalized.height * frame.height
        )
    }

    private func predictedID(app: String, name: String, frame: CGRect) -> String {
        let rounded = "\(Int(frame.midX))-\(Int(frame.midY))-\(Int(frame.width))-\(Int(frame.height))"
        return "predicted.\(app.lowercased()).\(name.lowercased()).\(rounded)"
            .replacingOccurrences(of: " ", with: "-")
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
                frame.width > 80,
                frame.height > 80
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

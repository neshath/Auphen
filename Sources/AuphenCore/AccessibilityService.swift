import Foundation
import AppKit
import ApplicationServices
import CoreGraphics

public protocol AccessibilityScanning {
    func scanFrontmostApplication() -> [AXTarget]
}

public struct AccessibilityScanDiagnostics: Sendable {
    public let isTrusted: Bool
    public let appName: String
    public let bundleIdentifier: String?
    public let rootCount: Int
    public let visitedCount: Int
    public let acceptedTargetCount: Int
    public let fallbackTargetCount: Int
    public let isUsingFallback: Bool
    public let fallbackReason: String?

    public init(
        isTrusted: Bool,
        appName: String,
        bundleIdentifier: String?,
        rootCount: Int,
        visitedCount: Int,
        acceptedTargetCount: Int,
        fallbackTargetCount: Int,
        isUsingFallback: Bool,
        fallbackReason: String?
    ) {
        self.isTrusted = isTrusted
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.rootCount = rootCount
        self.visitedCount = visitedCount
        self.acceptedTargetCount = acceptedTargetCount
        self.fallbackTargetCount = fallbackTargetCount
        self.isUsingFallback = isUsingFallback
        self.fallbackReason = fallbackReason
    }

    public static let empty = AccessibilityScanDiagnostics(
        isTrusted: false,
        appName: "Unknown",
        bundleIdentifier: nil,
        rootCount: 0,
        visitedCount: 0,
        acceptedTargetCount: 0,
        fallbackTargetCount: 0,
        isUsingFallback: false,
        fallbackReason: "Not scanned"
    )
}

public final class AccessibilityService: AccessibilityScanning {
    private let actionableRoles: Set<String> = [
        "AXButton",
        "AXMenuItem",
        "AXToolbarButton",
        "AXCheckbox",
        "AXRadioButton",
        "AXTextField",
        "AXSearchField",
        "AXSegmentedControl",
        "AXLink",
        "AXPopUpButton",
        "AXComboBox",
        "AXCell",
        "AXRow",
        "AXOutline",
        "AXTable",
        "AXBrowser",
        "AXWebArea",
        "AXImage",
        "AXStaticText"
    ]
    private let containerRoles: Set<String> = [
        "AXGroup",
        "AXScrollArea",
        "AXSplitterGroup",
        "AXToolbar",
        "AXWindow"
    ]
    private let diagnosticsLock = NSLock()
    private var diagnosticsStorage: AccessibilityScanDiagnostics = .empty
    private let maximumVisitedElements = 700
    private let maximumAcceptedTargets = 300

    public init() {}

    public var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    public var lastDiagnostics: AccessibilityScanDiagnostics {
        diagnosticsLock.lock()
        defer { diagnosticsLock.unlock() }
        return diagnosticsStorage
    }

    @discardableResult
    public func requestTrustPrompt() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func scanFrontmostApplication() -> [AXTarget] {
        let trusted = isTrusted
        guard trusted else {
            setDiagnostics(.init(
                isTrusted: false,
                appName: NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown",
                bundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                rootCount: 0,
                visitedCount: 0,
                acceptedTargetCount: 0,
                fallbackTargetCount: 0,
                isUsingFallback: false,
                fallbackReason: "Accessibility permission not trusted"
            ))
            return []
        }

        guard let app = appForScanning() else {
            setDiagnostics(.init(
                isTrusted: trusted,
                appName: "Unknown",
                bundleIdentifier: nil,
                rootCount: 0,
                visitedCount: 0,
                acceptedTargetCount: 0,
                fallbackTargetCount: 0,
                isUsingFallback: false,
                fallbackReason: "No app available for scanning"
            ))
            return []
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        let roots = traversalRoots(for: appElement)
        var visitedCount = 0
        var collected: [AXTarget] = []

        for root in roots {
            traverse(
                element: root,
                pid: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                into: &collected,
                depth: 0,
                visitedCount: &visitedCount
            )
        }

        if !collected.isEmpty {
            setDiagnostics(.init(
                isTrusted: trusted,
                appName: app.localizedName ?? "Unknown",
                bundleIdentifier: app.bundleIdentifier,
                rootCount: roots.count,
                visitedCount: visitedCount,
                acceptedTargetCount: collected.count,
                fallbackTargetCount: 0,
                isUsingFallback: false,
                fallbackReason: nil
            ))
            return collected
        }

        let fallback = fallbackTargets(for: app)
        setDiagnostics(.init(
            isTrusted: trusted,
            appName: app.localizedName ?? "Unknown",
            bundleIdentifier: app.bundleIdentifier,
            rootCount: roots.count,
            visitedCount: visitedCount,
            acceptedTargetCount: 0,
            fallbackTargetCount: fallback.count,
            isUsingFallback: true,
            fallbackReason: fallback.isEmpty ? "No AX targets and no window fallback" : "No accepted AX targets"
        ))
        return fallback
    }

    private func appForScanning() -> NSRunningApplication? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ownPID {
            return app
        }

        guard let pid = topWindowOwnerPID(excluding: ownPID) else { return NSWorkspace.shared.frontmostApplication }
        return NSRunningApplication(processIdentifier: pid)
    }

    private func traversalRoots(for appElement: AXUIElement) -> [AXUIElement] {
        var roots: [AXUIElement] = []

        if let focusedWindow = copyElementAttribute(appElement, kAXFocusedWindowAttribute) {
            roots.append(focusedWindow)
        }

        roots.append(contentsOf: copyElementArrayAttribute(appElement, kAXWindowsAttribute))
        roots.append(contentsOf: copyElementArrayAttribute(appElement, kAXChildrenAttribute))

        if roots.isEmpty {
            roots.append(appElement)
        }

        return roots
    }

    private func traverse(
        element: AXUIElement,
        pid: pid_t,
        bundleIdentifier: String?,
        into collected: inout [AXTarget],
        depth: Int,
        visitedCount: inout Int
    ) {
        guard depth < 12 else { return }
        guard visitedCount < maximumVisitedElements else { return }
        guard collected.count < maximumAcceptedTargets else { return }
        visitedCount += 1

        let role = copyStringAttribute(element, kAXRoleAttribute) ?? ""
        if isCandidateTarget(element: element, role: role),
           let snapshot = snapshot(for: element, pid: pid, bundleIdentifier: bundleIdentifier, role: role) {
            collected.append(AXTarget(snapshot: snapshot, element: element))
        }

        let children = copyChildren(element)
        for child in children {
            traverse(element: child, pid: pid, bundleIdentifier: bundleIdentifier, into: &collected, depth: depth + 1, visitedCount: &visitedCount)
        }
    }

    private func isCandidateTarget(element: AXUIElement, role: String) -> Bool {
        guard actionableRoles.contains(role) else { return false }
        guard let frame = copyFrame(element), frame.width >= 8, frame.height >= 8 else { return false }
        guard frame.width <= 2_200, frame.height <= 1_500 else { return false }
        if role == "AXImage" || role == "AXStaticText" {
            guard accessibleName(for: element) != nil else { return false }
            guard frame.width <= 260, frame.height <= 180 else { return false }
        }
        if containerRoles.contains(role) && accessibleName(for: element) == nil {
            return false
        }
        return copyBoolAttribute(element, kAXHiddenAttribute) != true
    }

    private func snapshot(for element: AXUIElement, pid: pid_t, bundleIdentifier: String?, role: String) -> AXTargetSnapshot? {
        let frame = copyFrame(element)
        let title = accessibleName(for: element)
        let identifier = copyStringAttribute(element, kAXIdentifierAttribute)
        let enabled = copyBoolAttribute(element, kAXEnabledAttribute) ?? true
        let visible = copyBoolAttribute(element, kAXHiddenAttribute).map { !$0 } ?? true

        guard let frame else { return nil }

        return AXTargetSnapshot(
            pid: pid,
            bundleIdentifier: bundleIdentifier,
            frame: frame,
            role: role,
            title: title,
            identifier: identifier,
            enabled: enabled,
            isVisible: visible
        )
    }

    private func accessibleName(for element: AXUIElement) -> String? {
        let values = [
            copyStringAttribute(element, kAXTitleAttribute),
            copyStringAttribute(element, kAXDescriptionAttribute),
            copyStringAttribute(element, kAXHelpAttribute),
            copyStringAttribute(element, kAXValueAttribute),
            copyStringAttribute(element, kAXIdentifierAttribute),
            copyStringAttribute(element, "AXFilename"),
            copyURLAttribute(element, "AXURL")?.lastPathComponent
        ]

        return values
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && !$0.hasPrefix("AX") }
    }

    private func copyChildren(_ element: AXUIElement) -> [AXUIElement] {
        let namedChildrenAttributes = [
            kAXChildrenAttribute,
            kAXVisibleChildrenAttribute,
            kAXRowsAttribute,
            kAXColumnsAttribute,
            kAXTabsAttribute,
            kAXContentsAttribute,
            kAXLinkedUIElementsAttribute,
            kAXDisclosedRowsAttribute,
            kAXSelectedChildrenAttribute,
            kAXSelectedRowsAttribute
        ]

        var children: [AXUIElement] = []
        for attribute in namedChildrenAttributes {
            children.append(contentsOf: copyElementArrayAttribute(element, attribute))
        }

        for attribute in copyAttributeNames(element) {
            children.append(contentsOf: copyElementArrayAttribute(element, attribute))
            if let child = copyElementAttribute(element, attribute) {
                children.append(child)
            }
        }

        return children
    }

    private func copyElementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func copyElementArrayAttribute(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard error == .success, let array = value as? [AXUIElement] else { return [] }
        return array
    }

    private func copyAttributeNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(element, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }

    private func copyFrame(_ element: AXUIElement) -> CGRect? {
        let position = copyPoint(element, attribute: kAXPositionAttribute)
        let size = copySize(element, attribute: kAXSizeAttribute)
        guard let position, let size else { return nil }
        let topLeftFrame = CGRect(origin: position, size: size)
        let screenMaxY = NSScreen.screens.map(\.frame.maxY).max() ?? (NSScreen.main?.frame.maxY ?? topLeftFrame.maxY)
        return ScreenCoordinateSpace.appKitFrame(fromTopLeftFrame: topLeftFrame, screenMaxY: screenMaxY)
    }

    private func copyPoint(_ element: AXUIElement, attribute: String) -> CGPoint? {
        guard let raw = copyValueAttribute(element, attribute) else { return nil }
        let axValue = raw as! AXValue
        guard AXValueGetType(axValue) == .cgPoint else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return point
    }

    private func copySize(_ element: AXUIElement, attribute: String) -> CGSize? {
        guard let raw = copyValueAttribute(element, attribute) else { return nil }
        let axValue = raw as! AXValue
        guard AXValueGetType(axValue) == .cgSize else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }

    private func copyValueAttribute(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return error == .success ? value : nil
    }

    private func copyStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        copyValueAttribute(element, attribute) as? String
    }

    private func copyURLAttribute(_ element: AXUIElement, _ attribute: String) -> URL? {
        copyValueAttribute(element, attribute) as? URL
    }

    private func copyBoolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool? {
        copyValueAttribute(element, attribute) as? Bool
    }

    private func fallbackTargets(for app: NSRunningApplication) -> [AXTarget] {
        guard let windowFrame = frontmostWindowFrame(for: app.processIdentifier) else { return [] }
        guard !looksLikeDesktopFrame(windowFrame) else { return [] }

        let candidates: [(String, String, CGPoint)] = [
            ("Close", "AXButton", CGPoint(x: windowFrame.minX + 20, y: windowFrame.maxY - 24)),
            ("Minimize", "AXButton", CGPoint(x: windowFrame.minX + 42, y: windowFrame.maxY - 24)),
            ("Zoom", "AXButton", CGPoint(x: windowFrame.minX + 64, y: windowFrame.maxY - 24)),
            ("Toolbar Left", "AXToolbarButton", CGPoint(x: windowFrame.minX + 120, y: windowFrame.maxY - 28)),
            ("Toolbar Center", "AXSearchField", CGPoint(x: windowFrame.midX, y: windowFrame.maxY - 28)),
            ("Toolbar Right", "AXToolbarButton", CGPoint(x: windowFrame.maxX - 90, y: windowFrame.maxY - 28)),
            ("Content Center", "AXGroup", CGPoint(x: windowFrame.midX, y: windowFrame.midY)),
            ("Content Lower", "AXGroup", CGPoint(x: windowFrame.midX, y: windowFrame.minY + windowFrame.height * 0.28))
        ]

        return candidates.map { title, role, point in
            let frame = CGRect(x: point.x - 18, y: point.y - 18, width: 36, height: 36)
            let snapshot = AXTargetSnapshot(
                pid: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                frame: frame,
                role: role,
                title: title,
                identifier: "fallback.\(title.replacingOccurrences(of: " ", with: "-").lowercased())",
                enabled: true
            )
            return AXTarget(snapshot: snapshot, element: nil)
        }
    }

    private func frontmostWindowFrame(for pid: pid_t) -> CGRect? {
        topWindowFrame(for: pid)
    }

    private func topWindowOwnerPID(excluding excludedPID: Int32) -> pid_t? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfo = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }

        for window in windowInfo {
            guard
                let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                ownerPID != excludedPID,
                isCandidateWindow(window)
            else {
                continue
            }

            return ownerPID
        }

        return nil
    }

    private func topWindowFrame(for pid: pid_t) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowInfo = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }

        for window in windowInfo {
            guard
                let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                ownerPID == pid,
                isCandidateWindow(window),
                let frame = appKitFrame(from: window)
            else {
                continue
            }

            return frame
        }

        return nil
    }

    private func looksLikeDesktopFrame(_ frame: CGRect) -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main else {
            return false
        }

        let widthRatio = frame.width / max(screen.frame.width, 1)
        let heightRatio = frame.height / max(screen.frame.height, 1)
        return widthRatio > 0.92 && heightRatio > 0.82
    }

    private func isCandidateWindow(_ window: [String: Any]) -> Bool {
        guard
            let layer = window[kCGWindowLayer as String] as? Int,
            layer == 0,
            let bounds = window[kCGWindowBounds as String] as? [String: Any],
            let width = number(bounds["Width"]),
            let height = number(bounds["Height"]),
            width > 80,
            height > 80
        else {
            return false
        }

        return true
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

    private func setDiagnostics(_ diagnostics: AccessibilityScanDiagnostics) {
        diagnosticsLock.lock()
        diagnosticsStorage = diagnostics
        diagnosticsLock.unlock()
    }
}

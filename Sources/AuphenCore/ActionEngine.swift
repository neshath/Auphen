import Foundation
import ApplicationServices
import CoreGraphics
import AppKit

public enum ActionError: Error {
    case missingElement
    case coordinateClickFailed
    case pressFailed(AXError)
}

public protocol ActionPerforming {
    func activate(target: AXTarget) throws
}

public final class ActionEngine: ActionPerforming {
    public init() {}

    public func activate(target: AXTarget) throws {
        let clickCount = clickCount(for: target.snapshot)
        if clickCount == 1, shouldTryAccessibilityPressFirst(target.snapshot), let element = target.element {
            do {
                try press(element: element)
                return
            } catch {
                // Predicted, canvas, and stubborn custom controls still need coordinate activation.
            }
        }

        do {
            try clickCenter(of: target.snapshot, clickCount: clickCount)
            return
        } catch {
            guard let element = target.element else { throw error }
            try press(element: element)
        }
    }

    private func press(element: AXUIElement) throws {
        let pressError = AXUIElementPerformAction(element, kAXPressAction as CFString)
        if pressError == .success { return }

        if let isEnabled = copyBoolAttribute(element, kAXEnabledAttribute), !isEnabled {
            throw ActionError.pressFailed(pressError)
        }

        throw ActionError.pressFailed(pressError)
    }

    private func clickCenter(of snapshot: AXTargetSnapshot, clickCount: Int) throws {
        let appKitPoint = CGPoint(x: snapshot.frame.midX, y: snapshot.frame.midY)
        let eventPoint = quartzPoint(fromAppKitPoint: appKitPoint)
        CGWarpMouseCursorPosition(eventPoint)
        CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            throw ActionError.coordinateClickFailed
        }

        let repeats = max(1, min(clickCount, 2))
        for clickIndex in 1...repeats {
            guard
                let moved = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: eventPoint, mouseButton: .left),
                let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: eventPoint, mouseButton: .left),
                let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: eventPoint, mouseButton: .left)
            else {
                throw ActionError.coordinateClickFailed
            }

            moved.flags = []
            down.flags = []
            up.flags = []
            down.setIntegerValueField(.mouseEventClickState, value: Int64(clickIndex))
            up.setIntegerValueField(.mouseEventClickState, value: Int64(clickIndex))
            moved.post(tap: .cghidEventTap)
            usleep(25_000)
            down.post(tap: .cghidEventTap)
            usleep(45_000)
            up.post(tap: .cghidEventTap)
            if repeats > 1 {
                usleep(95_000)
            }
        }
    }

    private func quartzPoint(fromAppKitPoint point: CGPoint) -> CGPoint {
        let screenMaxY = NSScreen.screens.map(\.frame.maxY).max() ?? point.y
        return ScreenCoordinateSpace.quartzPoint(fromAppKitPoint: point, screenMaxY: screenMaxY)
    }

    private func copyBoolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? Bool
    }

    private func clickCount(for snapshot: AXTargetSnapshot) -> Int {
        if shouldOpenWithDoubleClick(snapshot) {
            return 2
        }
        return 1
    }

    private func shouldOpenWithDoubleClick(_ snapshot: AXTargetSnapshot) -> Bool {
        if hasKnownFileExtension(snapshot.title) || hasKnownFileExtension(snapshot.identifier) {
            return true
        }

        let bundle = snapshot.bundleIdentifier?.lowercased() ?? ""
        let role = snapshot.role
        let finderLike = bundle == "com.apple.finder" || bundle.contains("finder")
        let fileLikeRoles: Set<String> = ["AXImage", "AXStaticText", "AXCell", "AXRow", "AXBrowserCell", "AXOutlineRow"]
        let singleClickRoles: Set<String> = ["AXButton", "AXToolbarButton", "AXMenuItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXSearchField", "AXTextField"]

        if singleClickRoles.contains(role) {
            return false
        }

        return finderLike && fileLikeRoles.contains(role)
    }

    private func shouldTryAccessibilityPressFirst(_ snapshot: AXTargetSnapshot) -> Bool {
        if snapshot.source != .accessibility {
            return false
        }

        switch snapshot.role {
        case "AXButton", "AXToolbarButton", "AXMenuItem", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXComboBox":
            return true
        default:
            return false
        }
    }

    private func hasKnownFileExtension(_ value: String?) -> Bool {
        guard let value = value?.lowercased() else { return false }
        let extensions = [
            ".png", ".jpg", ".jpeg", ".heic", ".webp", ".gif", ".tiff",
            ".pdf", ".doc", ".docx", ".pages", ".txt", ".rtf",
            ".mp4", ".mov", ".mp3", ".wav", ".zip", ".dmg"
        ]
        return extensions.contains { value.contains($0) }
    }
}

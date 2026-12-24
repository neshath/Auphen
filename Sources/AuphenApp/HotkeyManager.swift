import AppKit
import AuphenCore

@MainActor
final class HotkeyManager {
    private let handler: () -> Void
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var settingsStore: SettingsStore
    private var tapDetector = ModifierTapDetector()

    private static let watchedEvents: NSEvent.EventTypeMask = [
        .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel
    ]
    private static let modifierKeys: NSEvent.ModifierFlags = [.control, .option, .command, .shift]

    init(settingsStore: SettingsStore, handler: @escaping () -> Void) {
        self.settingsStore = settingsStore
        self.handler = handler
    }

    func registerDefaultToggleHotKey() {
        unregister()
        tapDetector.otherInput()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: Self.watchedEvents) { [weak self] event in
            self?.handle(event: event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.watchedEvents) { [weak self] event in
            guard let self else { return event }
            return self.handle(event: event) ? nil : event
        }
    }

    func reconfigure() {
        registerDefaultToggleHotKey()
    }

    private func unregister() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
    }

    @discardableResult
    private func handle(event: NSEvent) -> Bool {
        if settingsStore.hotkeyKeyCode < 0 {
            handleModifierTap(event: event)
            return false
        }

        if event.type == .keyDown, matchesKeyHotkey(event) {
            handler()
            return true
        }
        return false
    }

    /// Opens the overlay when the modifier is tapped alone. Shortcuts such as Control-C are left alone.
    private func handleModifierTap(event: NSEvent) {
        guard event.type == .flagsChanged else {
            tapDetector.otherInput()
            return
        }
        let required = NSEvent.ModifierFlags(rawValue: UInt(settingsStore.hotkeyModifiers)).intersection(Self.modifierKeys)
        let flags = event.modifierFlags.intersection(Self.modifierKeys)
        let isDown = !required.isEmpty && flags.contains(required)
        let hasOthers = !flags.subtracting(required).isEmpty
        if tapDetector.modifiersChanged(isDown: isDown, hasOtherModifiers: hasOthers, at: event.timestamp) {
            handler()
        }
    }

    private func matchesKeyHotkey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let configuredModifiers = NSEvent.ModifierFlags(rawValue: UInt(settingsStore.hotkeyModifiers))
        if configuredModifiers.isEmpty {
            return event.keyCode == UInt16(settingsStore.hotkeyKeyCode) && flags.isEmpty
        }
        return event.keyCode == UInt16(settingsStore.hotkeyKeyCode) && flags.contains(configuredModifiers)
    }
}

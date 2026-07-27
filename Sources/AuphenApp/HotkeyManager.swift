import AppKit

@MainActor
final class HotkeyManager {
    private let handler: () -> Void
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var settingsStore: SettingsStore
    private var modifierOnlyIsDown = false
    private var lastModifierOnlyTriggerAt: Date = .distantPast

    init(settingsStore: SettingsStore, handler: @escaping () -> Void) {
        self.settingsStore = settingsStore
        self.handler = handler
    }

    func registerDefaultToggleHotKey() {
        unregister()
        modifierOnlyIsDown = false
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            self?.handle(event: event)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            if self.handle(event: event) {
                return nil
            }
            return event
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
        if isModifierOnlyHotkey {
            return handleModifierOnly(event: event)
        }

        if event.type == .keyDown, matchesKeyHotkey(event) {
            handler()
            return true
        }
        return false
    }

    private var isModifierOnlyHotkey: Bool {
        settingsStore.hotkeyKeyCode < 0
    }

    private func handleModifierOnly(event: NSEvent) -> Bool {
        guard event.type == .flagsChanged else { return false }
        let requiredModifiers = NSEvent.ModifierFlags(rawValue: UInt(settingsStore.hotkeyModifiers))
            .intersection(.deviceIndependentFlagsMask)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isDown = !requiredModifiers.isEmpty && flags.contains(requiredModifiers)

        if isDown && !modifierOnlyIsDown {
            modifierOnlyIsDown = true
            let now = Date()
            guard now.timeIntervalSince(lastModifierOnlyTriggerAt) > 0.22 else { return true }
            lastModifierOnlyTriggerAt = now
            handler()
            return true
        }

        if !isDown {
            modifierOnlyIsDown = false
        }
        return false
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

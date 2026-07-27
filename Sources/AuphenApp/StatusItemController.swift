import AppKit
import AuphenCore

@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem

    init(coordinator: AppCoordinator, quitAction: @escaping () -> Void) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.coordinator = coordinator
        self.quitAction = quitAction

        guard let button = statusItem.button else { return }

        button.title = "Auphen"
        if let logo = BrandAssets.templateLogoImage(preferredSize: 18) {
            logo.size = NSSize(width: 18, height: 18)
            button.image = logo
        } else {
            button.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Auphen")
            button.image?.isTemplate = true
        }
        button.imagePosition = .imageLeading
        button.toolTip = "Auphen"

        let menu = NSMenu()
        let status = NSMenuItem(title: coordinator.permissionSummary, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Try Auphen Overlay", action: #selector(toggleOverlay(_:)), keyEquivalent: " "))
        menu.addItem(NSMenuItem(title: "Open Launch Checklist", action: #selector(openSettings(_:)), keyEquivalent: ","))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Grant Accessibility", action: #selector(requestAccessibilityPermission(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Grant Screen Recording", action: #selector(requestScreenRecordingPermission(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Open Accessibility Settings", action: #selector(openAccessibilitySettings(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Open Screen Recording Settings", action: #selector(openScreenRecordingSettings(_:)), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Toggle Debug HUD", action: #selector(toggleDebugOverlay(_:)), keyEquivalent: "d"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        for item in menu.items where item.action != nil {
            item.target = self
        }

    }

    private weak var coordinator: AppCoordinator?
    private let quitAction: () -> Void

    @objc private func toggleOverlay(_ sender: Any?) {
        coordinator?.toggleOverlay()
    }

    @objc private func toggleDebugOverlay(_ sender: Any?) {
        coordinator?.toggleDebugOverlay()
    }

    @objc private func requestAccessibilityPermission(_ sender: Any?) {
        coordinator?.requestAccessibilityPermission()
    }

    @objc private func requestScreenRecordingPermission(_ sender: Any?) {
        coordinator?.requestScreenRecordingPermission()
    }

    @objc private func openAccessibilitySettings(_ sender: Any?) {
        coordinator?.openAccessibilitySettings()
    }

    @objc private func openScreenRecordingSettings(_ sender: Any?) {
        coordinator?.openScreenRecordingSettings()
    }

    @objc private func openSettings(_ sender: Any?) {
        coordinator?.settingsViewModel.openSettingsWindow()
    }

    @objc private func quit(_ sender: Any?) {
        quitAction()
    }
}

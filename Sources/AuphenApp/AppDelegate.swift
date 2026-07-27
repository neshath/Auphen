import AppKit
import SwiftUI
import AuphenCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()

    private var hotkeyManager: HotkeyManager?
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        coordinator.bootstrap()

        hotkeyManager = HotkeyManager(settingsStore: coordinator.settingsStore) { [weak self] in
            self?.coordinator.toggleOverlay()
        }
        hotkeyManager?.registerDefaultToggleHotKey()

        statusItemController = StatusItemController(
            coordinator: coordinator,
            quitAction: { NSApp.terminate(nil) }
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleHotkeyChanged(_:)),
            name: .auphenHotkeyChanged,
            object: nil
        )
    }

    @objc private func handleHotkeyChanged(_ notification: Notification) {
        hotkeyManager?.reconfigure()
    }
}

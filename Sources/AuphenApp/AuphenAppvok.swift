import SwiftUI
import AppKit
import AppIntents
import AuphenCore

@main
struct AuphenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsRootView(viewModel: appDelegate.coordinator.settingsViewModel)
        }
    }
}

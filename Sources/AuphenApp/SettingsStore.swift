import Foundation
import AppKit
import ApplicationServices
import CoreGraphics
import SwiftUI
import AuphenCore

@MainActor
final class SettingsStore: ObservableObject {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        migrateDefaultHotkeyToControlIfNeeded()
    }

    var hotkeyKeyCode: Int {
        get { defaults.object(forKey: "auphen.hotkeyKeyCode") as? Int ?? -1 }
        set { defaults.set(newValue, forKey: "auphen.hotkeyKeyCode") }
    }

    var hotkeyModifiers: Int {
        get { defaults.object(forKey: "auphen.hotkeyModifiers") as? Int ?? Int(NSEvent.ModifierFlags.control.rawValue) }
        set { defaults.set(newValue, forKey: "auphen.hotkeyModifiers") }
    }

    var pathWidth: Double {
        get { defaults.object(forKey: "auphen.pathWidth") as? Double ?? 3.0 }
        set { defaults.set(newValue, forKey: "auphen.pathWidth") }
    }

    var animationSpeed: Double {
        get { defaults.object(forKey: "auphen.animationSpeed") as? Double ?? 1.0 }
        set { defaults.set(newValue, forKey: "auphen.animationSpeed") }
    }

    var maximumTargets: Int {
        get { defaults.object(forKey: "auphen.maximumTargets") as? Int ?? 24 }
        set { defaults.set(newValue, forKey: "auphen.maximumTargets") }
    }

    var showLabels: Bool {
        get { defaults.object(forKey: "auphen.showLabels") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "auphen.showLabels") }
    }

    var selectedProfile: String {
        get { defaults.string(forKey: "auphen.selectedProfile") ?? "Auto" }
        set { defaults.set(newValue, forKey: "auphen.selectedProfile") }
    }

    var mobilityClass: MobilityClass {
        get {
            let rawValue = defaults.string(forKey: "auphen.mobilityClass") ?? MobilityClass.m1.rawValue
            return MobilityClass(rawValue: rawValue) ?? .m1
        }
        set { defaults.set(newValue.rawValue, forKey: "auphen.mobilityClass") }
    }

    var jerkClass: JerkClass {
        get {
            let rawValue = defaults.string(forKey: "auphen.jerkClass") ?? JerkClass.j1.rawValue
            return JerkClass(rawValue: rawValue) ?? .j1
        }
        set { defaults.set(newValue.rawValue, forKey: "auphen.jerkClass") }
    }

    var confirmsRiskyActions: Bool {
        get { defaults.object(forKey: "auphen.confirmsRiskyActions") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "auphen.confirmsRiskyActions") }
    }

    var adaptsToTremor: Bool {
        get { defaults.object(forKey: "auphen.adaptsToTremor") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "auphen.adaptsToTremor") }
    }

    private func migrateDefaultHotkeyToControlIfNeeded() {
        let migrationKey = "auphen.didMigrateDefaultHotkeyToControl"
        guard !defaults.bool(forKey: migrationKey) else { return }

        let storedKeyCode = defaults.object(forKey: "auphen.hotkeyKeyCode") as? Int
        let storedModifiers = defaults.object(forKey: "auphen.hotkeyModifiers") as? Int
        let oldDefaultModifiers = Int(NSEvent.ModifierFlags.option.rawValue)
        if storedKeyCode == nil || (storedKeyCode == 49 && (storedModifiers == nil || storedModifiers == oldDefaultModifiers)) {
            defaults.set(-1, forKey: "auphen.hotkeyKeyCode")
            defaults.set(Int(NSEvent.ModifierFlags.control.rawValue), forKey: "auphen.hotkeyModifiers")
        }
        defaults.set(true, forKey: migrationKey)
    }
}

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var profileNames: [String] = []
    @Published var selectedProfile: String = "Auto"
    @Published var hotkeyKeyCode: Int = -1
    @Published var usesControlModifier: Bool = true
    @Published var pathWidth: Double = 3.0
    @Published var animationSpeed: Double = 1.0
    @Published var maximumTargets: Int = 24
    @Published var showLabels: Bool = true
    @Published var confirmsRiskyActions: Bool = true
    @Published var adaptsToTremor: Bool = true
    @Published var mobilityClass: MobilityClass = .m1
    @Published var jerkClass: JerkClass = .j1
    @Published var profileApplyStatus: String = ""
    @Published var metricsSummary: UsageSummary = .init()
    @Published var accessibilityGranted: Bool = false
    @Published var screenRecordingGranted: Bool = false

    private let store: SettingsStore
    private let profileStore: ProfileStore
    private let metricsStore: MetricsStore
    private var settingsWindow: NSWindow?

    init(store: SettingsStore, profileStore: ProfileStore, metricsStore: MetricsStore) {
        self.store = store
        self.profileStore = profileStore
        self.metricsStore = metricsStore
        synchronizeFromStore()
        loadProfiles()
    }

    func synchronizeFromStore() {
        selectedProfile = store.selectedProfile
        hotkeyKeyCode = store.hotkeyKeyCode
        let modifiers = NSEvent.ModifierFlags(rawValue: UInt(store.hotkeyModifiers))
        usesControlModifier = hotkeyKeyCode < 0 || modifiers.contains(.control)
        pathWidth = store.pathWidth
        animationSpeed = store.animationSpeed
        maximumTargets = store.maximumTargets
        showLabels = store.showLabels
        confirmsRiskyActions = store.confirmsRiskyActions
        adaptsToTremor = store.adaptsToTremor
        mobilityClass = store.mobilityClass
        jerkClass = store.jerkClass
        profileApplyStatus = appliedProfileSummary()
        refreshPermissions()
    }

    func refreshPermissions() {
        accessibilityGranted = AXIsProcessTrusted()
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
    }

    func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
        refreshPermissions()
    }

    func requestScreenRecordingPermission() {
        _ = CGRequestScreenCaptureAccess()
        refreshPermissions()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    func persist() {
        store.selectedProfile = selectedProfile
        store.hotkeyKeyCode = hotkeyKeyCode
        let shouldUseControl = hotkeyKeyCode < 0 || usesControlModifier
        store.hotkeyModifiers = shouldUseControl ? Int(NSEvent.ModifierFlags.control.rawValue) : 0
        store.pathWidth = pathWidth
        store.animationSpeed = animationSpeed
        store.maximumTargets = maximumTargets
        store.showLabels = showLabels
        store.confirmsRiskyActions = confirmsRiskyActions
        store.adaptsToTremor = adaptsToTremor
        store.mobilityClass = mobilityClass
        store.jerkClass = jerkClass
        NotificationCenter.default.post(name: .auphenHotkeyChanged, object: nil)
    }

    func applyPersonalizationProfile() {
        store.mobilityClass = mobilityClass
        store.jerkClass = jerkClass
        profileApplyStatus = appliedProfileSummary()
    }

    private func appliedProfileSummary() -> String {
        "Applied \(store.mobilityClass.rawValue.uppercased()) / \(store.jerkClass.rawValue.uppercased())"
    }

    func resetMetrics() {
        metricsStore.reset()
        metricsSummary = metricsStore.currentSummary()
    }

    func loadProfiles() {
        let uniqueProfiles = Array(Set(profileStore.allProfiles().map(\.bundleIdentifier))).sorted()
        profileNames = ["Auto"] + uniqueProfiles
        if !profileNames.contains(selectedProfile) {
            selectedProfile = profileNames.first ?? "Auto"
        }
    }

    func openSettingsWindow() {
        if settingsWindow == nil {
            let view = SettingsRootView(viewModel: self)
            let hosting = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 820), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.center()
            window.title = "Auphen Settings"
            window.contentView = hosting
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

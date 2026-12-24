import AppKit
import SwiftUI
import AuphenCore

struct SettingsRootView: View {
    @ObservedObject var viewModel: SettingsViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero
                launchChecklist
                personalizedProfile
                quadrantZoomStatus
                interactionControls
                metricsAndPrivacy
            }
            .padding(24)
        }
        .background(
            LinearGradient(
                colors: [
                    Color(nsColor: NSColor(calibratedRed: 0.04, green: 0.06, blue: 0.09, alpha: 1)),
                    Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.15, alpha: 1))
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .foregroundStyle(.white)
        .frame(minWidth: 680, minHeight: 700)
        .onAppear { viewModel.refreshPermissions() }
        .onChange(of: viewModel.selectedProfile) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.hotkeyKeyCode) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.usesControlModifier) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.pathWidth) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.animationSpeed) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.maximumTargets) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.showLabels) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.confirmsRiskyActions) { _, _ in viewModel.persist() }
        .onChange(of: viewModel.adaptsToTremor) { _, _ in viewModel.persist() }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 18) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.12))
                    .overlay(
                        Circle()
                            .stroke(.white.opacity(0.34), lineWidth: 1)
                    )
                    .shadow(color: .cyan.opacity(0.28), radius: 22, x: 0, y: 0)

                if let logo = BrandAssets.logoImage(preferredSize: 96) {
                    Image(nsImage: logo)
                        .resizable()
                        .scaledToFit()
                        .padding(14)
                        .foregroundStyle(.white)
                } else {
                    Image(systemName: "scope")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            .frame(width: 78, height: 78)

            VStack(alignment: .leading, spacing: 10) {
                Text("Auphen")
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                Text("A predictive desktop control layer for people who struggle with precise cursor movement.")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.82))
                Text("Tap Control, aim toward a glowing path, then hold still or click.")
                    .font(.callout)
                    .foregroundStyle(Color.cyan.opacity(0.9))
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(accent: .cyan))
    }

    private var launchChecklist: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Launch Checklist")
            PermissionRow(
                title: "Accessibility",
                detail: "Reads app controls and activates native buttons.",
                granted: viewModel.accessibilityGranted,
                primaryAction: viewModel.requestAccessibilityPermission,
                secondaryAction: viewModel.openAccessibilitySettings
            )
            PermissionRow(
                title: "Screen Recording",
                detail: "Adds local OCR targets when apps expose incomplete Accessibility data.",
                granted: viewModel.screenRecordingGranted,
                primaryAction: viewModel.requestScreenRecordingPermission,
                secondaryAction: viewModel.openScreenRecordingSettings
            )
            HStack {
                Label("Demo path", systemImage: "sparkles")
                    .foregroundStyle(.white.opacity(0.86))
                Spacer()
                Text("Finder -> Calendar -> Safari")
                    .foregroundStyle(Color.cyan.opacity(0.95))
            }
            .font(.callout)
        }
        .padding(18)
        .background(cardBackground(accent: .blue))
    }

    private var interactionControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Overlay Controls")
            Picker("Profile", selection: $viewModel.selectedProfile) {
                ForEach(viewModel.profileNames, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .pickerStyle(.menu)

            HStack {
                Picker("Trigger Key", selection: $viewModel.hotkeyKeyCode) {
                    Text("Control").tag(-1)
                    Text("Space").tag(49)
                    Text("Return").tag(36)
                    Text("Period").tag(47)
                }
                .pickerStyle(.segmented)
                Toggle("Use Control", isOn: $viewModel.usesControlModifier)
            }

            Stepper(value: $viewModel.maximumTargets, in: 1...36) {
                Text("Visible targets: \(viewModel.maximumTargets)")
            }
            Stepper(value: $viewModel.pathWidth, in: 1...8, step: 0.5) {
                Text("Glow strength: \(viewModel.pathWidth, specifier: "%.1f")")
            }
            Toggle("Show target labels", isOn: $viewModel.showLabels)
            Toggle("Ask twice before risky buttons such as Delete and Send", isOn: $viewModel.confirmsRiskyActions)
            Toggle("Add more help automatically when my hand shakes", isOn: $viewModel.adaptsToTremor)
        }
        .padding(18)
        .background(cardBackground(accent: .purple))
    }

    private var personalizedProfile: some View {
        let tuning = AssistanceTuning.tuned(mobility: viewModel.mobilityClass, jerk: viewModel.jerkClass)

        return VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Personalized Control Profile")
            Text("Auphen adapts to mobility range and jerk level. Higher M/J profiles use a larger intent zone, stronger smoothing, fewer simultaneous targets, and slower confirmation.")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.76))

            Picker("Mobility", selection: $viewModel.mobilityClass) {
                ForEach(MobilityClass.allCases) { mobility in
                    Text(mobility.title).tag(mobility)
                }
            }
            .pickerStyle(.menu)

            Text(viewModel.mobilityClass.detail)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))

            Picker("Jerk / shakiness", selection: $viewModel.jerkClass) {
                ForEach(JerkClass.allCases) { jerk in
                    Text(jerk.title).tag(jerk)
                }
            }
            .pickerStyle(.menu)

            Text(viewModel.jerkClass.detail)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))

            HStack(spacing: 10) {
                TuningPill(title: "Arc", value: "\(Int((tuning.arcAngleRadians * 180 / .pi).rounded())) deg")
                TuningPill(title: "Targets", value: "\(tuning.maximumTargets)")
                TuningPill(title: "Latch", value: String(format: "%.1fs", tuning.latchDelay))
                TuningPill(title: "Click", value: String(format: "%.1fs", tuning.autoClickDelay))
            }

            HStack(spacing: 12) {
                Button("Apply Profile") {
                    viewModel.applyPersonalizationProfile()
                }
                .keyboardShortcut(.defaultAction)

                Text(viewModel.profileApplyStatus)
                    .font(.callout)
                    .foregroundStyle(Color.cyan.opacity(0.9))

                Spacer()
            }
        }
        .padding(18)
        .background(cardBackground(accent: .cyan))
    }

    private var quadrantZoomStatus: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle("Quadrant Zoom")
                Spacer()
                Text("Next build")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.18), in: Capsule())
                    .foregroundStyle(Color.orange.opacity(0.96))
            }

            Text("Not active in this build. Current Auphen maps, ranks, stabilizes, labels, and activates UI targets. True quadrant zoom still needs screen-capture cropping and a magnified render layer for the active arc/quadrant.")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.76))
        }
        .padding(18)
        .background(cardBackground(accent: .orange))
    }

    private var metricsAndPrivacy: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Privacy and Metrics")
            Text("Auphen runs locally. It uses native Accessibility, local OCR, and per-app prediction maps. No cloud, no analytics SDK, no uploaded screenshots.")
                .foregroundStyle(.white.opacity(0.76))
            HStack {
                Button("Refresh Permission Status") {
                    viewModel.refreshPermissions()
                }
                Button("Reset Local Metrics") {
                    viewModel.resetMetrics()
                }
                Spacer()
            }
        }
        .padding(18)
        .background(cardBackground(accent: .mint))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(.white.opacity(0.96))
    }

    private func cardBackground(accent: Color) -> some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.white.opacity(0.07))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(accent.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: accent.opacity(0.18), radius: 18, x: 0, y: 0)
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let primaryAction: () -> Void
    let secondaryAction: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: granted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(granted ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.68))
            }
            Spacer()
            Button(granted ? "Ready" : "Grant") {
                primaryAction()
            }
            .disabled(granted)
            Button("Settings") {
                secondaryAction()
            }
        }
        .padding(14)
        .background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct TuningPill: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.58))
            Text(value)
                .font(.headline)
                .foregroundStyle(.white.opacity(0.94))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension Notification.Name {
    static let auphenHotkeyChanged = Notification.Name("AuphenHotkeyChanged")
}

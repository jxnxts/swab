import AppKit
import SwabCore
import SwiftUI

/// The settings page, shown in place of the panel's main page.
struct SettingsView: View {
    @Bindable var model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.s) {
                Button(action: close) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction)
                .help(L("Back"))
                .accessibilityLabel(L("Back"))
                Text(L("Settings"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }

            group(L("Menu bar")) {
                SwitchRow(title: L("Show memory"), isOn: $model.showPercent)
                SwitchRow(title: L("Show CPU"), isOn: $model.showCPU)
            }

            group(L("General")) {
                SwitchRow(title: L("Notify when memory or disk is critical"), isOn: $model.notifyAlerts)
                SwitchRow(title: L("Open at login"), isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                HStack(spacing: Space.m) {
                    Text(L("Language")).accessibilityHidden(true)
                    Spacer(minLength: Space.xs)
                    Picker(L("Language"), selection: $model.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.name).tag(language)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .controlSize(.small)
                }
                .frame(minHeight: 24)
            }

            if let result = model.lastResult {
                Text(result)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: Space.m) {
                Text(verbatim: "\(SwabInfo.name) \(SwabInfo.version)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("Quit Swab")) { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.leading, Space.l)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: Space.m) {
                content()
            }
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .groupedBox()
        }
    }
}

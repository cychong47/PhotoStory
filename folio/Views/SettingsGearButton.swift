import SwiftUI
import AppKit

struct SettingsToolbarControls: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(spacing: Theme.Layout.small) {
            Menu {
                Picker("Appearance", selection: $settings.appTheme) {
                    Label("System", systemImage: "desktopcomputer").tag("system")
                    Label("Light", systemImage: "sun.max").tag("light")
                    Label("Dark", systemImage: "moon").tag("dark")
                }
                .pickerStyle(.inline)
            } label: {
                Label("Appearance", systemImage: "circle.lefthalf.filled")
                    .labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden)
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Appearance")
            .accessibilityLabel("Appearance")
            SettingsGearButton()
        }
    }
}

private struct SettingsGearButton: View {
    var body: some View {
        Group {
            if #available(macOS 14.0, *) {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
            } else {
                Button {
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
            }
        }
        .labelStyle(.iconOnly)
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}

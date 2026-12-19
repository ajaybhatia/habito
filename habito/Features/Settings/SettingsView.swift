import SwiftUI

struct SettingsView: View {
    @Environment(AppearanceStore.self) private var appearanceStore

    private var appName: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? "Habito"
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        Form {
            Section("Appearance") {
                ForEach(AppAppearance.allCases) { option in
                    let isSelected = appearanceStore.appearance == option
                    Button {
                        appearanceStore.appearance = option
                    } label: {
                        HStack {
                            Text(option.title)
                                .foregroundStyle(Color(.habitoTextPrimary))
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: HabitoMetrics.minTapTarget)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.title)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("settings.appearance.\(option.rawValue)")
                }
            }

            Section("About") {
                LabeledContent("App", value: appName)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings.about.name")
                LabeledContent("Version", value: appVersion)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings.about.version")
                LabeledContent("Build", value: buildNumber)
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("settings.about.build")
                NavigationLink(value: SettingsDestination.license) {
                    LabeledContent("License", value: "MIT")
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.about.license")
            }
        }
        .navigationTitle("Settings")
        .navigationDestination(for: SettingsDestination.self) { destination in
            switch destination {
            case .license:
                LicenseView()
            }
        }
        .accessibilityIdentifier("settings.view")
    }
}

private enum SettingsDestination: Hashable {
    case license
}

#Preview {
    NavigationStack {
        SettingsView()
            .environment(AppearanceStore(defaults: .standard))
    }
}

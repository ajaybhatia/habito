import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(AppearanceStore.self) private var appearanceStore

    @AppStorage("habito.unit.weight") private var weightUnit: WeightUnit = .kg
    @AppStorage("habito.unit.water") private var waterUnit: WaterUnit = .ml
    @AppStorage("habito.unit.distance") private var distanceUnit: DistanceUnit = .km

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
            AccountSection()

            SyncSection()

            BackupSection()

            RemindersSection()

            PrivacySection()

            Section {
                Picker("Weight", selection: $weightUnit) {
                    ForEach(WeightUnit.allCases) { unit in
                        Text(unit.displayName).tag(unit)
                    }
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.units.weight")

                Picker("Water", selection: $waterUnit) {
                    ForEach(WaterUnit.allCases) { unit in
                        Text(unit.displayName).tag(unit)
                    }
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.units.water")

                Picker("Distance", selection: $distanceUnit) {
                    ForEach(DistanceUnit.allCases) { unit in
                        Text(unit.displayName).tag(unit)
                    }
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.units.distance")
            } header: {
                Text("Units")
                    .accessibilityIdentifier("settings.units.section")
            } footer: {
                Text("Values are stored canonically (kg, ml, km) and converted for display.")
            }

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
                NavigationLink {
                    LicenseView()
                } label: {
                    LabeledContent("License", value: "MIT")
                }
                .frame(minHeight: HabitoMetrics.minTapTarget)
                .accessibilityIdentifier("settings.about.license")
            }
        }
        .navigationTitle("Settings")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.view")
    }
}

#Preview {
    if let store = try? HabitoStore.makeContainer(appGroupID: AppEnvironment.defaultAppGroupID, inMemory: true) {
        NavigationStack {
            SettingsView()
                .modelContainer(store.container)
                .environment(AppearanceStore(defaults: .standard))
                .environment(AccountSyncCoordinator(environment: AppEnvironment(), modelContainer: store.container))
                .environment(AppLockController(settings: PrivacySettingsStore(defaults: .standard)))
                .environment(
                    RemindersCoordinator(
                        modelContainer: store.container,
                        settingsStore: ReminderSettingsStore(defaults: .standard),
                        deviceID: "preview",
                        notificationCenter: InMemoryNotificationCenter()
                    )
                )
        }
    }
}

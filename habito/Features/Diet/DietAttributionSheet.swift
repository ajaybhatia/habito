import SwiftUI

struct DietAttributionSheet: View {
    let meta: IFCTDatasetMeta?
    let measuresNote: String?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Indian Food Composition Tables (IFCT 2017)") {
                    Text(ifctAttributionText)
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .accessibilityIdentifier("diet.attribution.ifct")

                    if let dataset = meta?.dataset, !dataset.isEmpty {
                        LabeledContent("Dataset", value: dataset)
                            .font(.subheadline)
                    }
                    if let source = meta?.source, !source.isEmpty {
                        LabeledContent("Source", value: source)
                            .font(.subheadline)
                    }
                    if let license = meta?.license, !license.isEmpty {
                        LabeledContent("License", value: license)
                            .font(.subheadline)
                    }
                    if let count = meta?.count {
                        LabeledContent("Foods bundled", value: "\(count)")
                            .font(.subheadline)
                    }
                    if let measuresNote, !measuresNote.isEmpty {
                        Text(measuresNote)
                            .font(.caption)
                            .foregroundStyle(Color(.habitoTextSecondary))
                    }
                }

                Section("Open Food Facts") {
                    Text("Online name search and barcode lookups are provided by Open Food Facts under the Open Database License (ODbL). Results are cached locally on your device for 30 days.")
                        .font(.subheadline)
                        .foregroundStyle(Color(.habitoTextPrimary))
                        .accessibilityIdentifier("diet.attribution.off")
                }

                Section("Nutrition Disclaimer") {
                    Text("Nutrition values are informational estimates derived from reference composition tables and community product submissions. Verify packaged labels when precision matters.")
                        .font(.caption)
                        .foregroundStyle(Color(.habitoTextSecondary))
                }
            }
            .navigationTitle("Data Attribution")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .frame(minHeight: HabitoMetrics.minTapTarget)
                    .accessibilityIdentifier("diet.attribution.done")
                }
            }
        }
        .accessibilityIdentifier("diet.attribution.sheet")
    }

    private var ifctAttributionText: String {
        if let attribution = meta?.attribution, !attribution.isEmpty {
            return attribution
        }
        return "Nutrition data from ICMR-NIN Indian Food Composition Tables 2017 (National Institute of Nutrition, Hyderabad). Packaged dataset by @ifct2017/compositions@2.0.9 (MIT)."
    }
}

#Preview {
    DietAttributionSheet(meta: nil, measuresNote: nil)
}

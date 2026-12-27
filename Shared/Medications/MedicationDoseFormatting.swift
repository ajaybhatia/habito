import Foundation

nonisolated enum MedicationDoseFormatting {
    static func amount(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }
}

import Foundation

enum BodyEditorTarget: Identifiable {
    case weight(existingKg: Double?)
    case waterAdd
    case waterEdit(existingMl: Double?)
    case sleep(existingMinutes: Double?)
    case mood(existingValue: Int?)

    var id: String {
        switch self {
        case .weight: "weight"
        case .waterAdd: "waterAdd"
        case .waterEdit: "waterEdit"
        case .sleep: "sleep"
        case .mood: "mood"
        }
    }

    var kind: BodyMetricKind {
        switch self {
        case .weight: .weight
        case .waterAdd, .waterEdit: .water
        case .sleep: .sleep
        case .mood: .mood
        }
    }

    var title: String {
        switch self {
        case .weight(let existing): existing == nil ? "Log Weight" : "Edit Weight"
        case .waterAdd: "Add Water"
        case .waterEdit(let existing): existing == nil ? "Log Water" : "Edit Water"
        case .sleep(let existing): existing == nil ? "Log Sleep" : "Edit Sleep"
        case .mood(let existing): existing == nil ? "Log Mood" : "Edit Mood"
        }
    }

    var hasExistingValue: Bool {
        switch self {
        case .weight(let v): v != nil
        case .waterAdd: false
        case .waterEdit(let v): v != nil
        case .sleep(let v): v != nil
        case .mood(let v): v != nil
        }
    }
}

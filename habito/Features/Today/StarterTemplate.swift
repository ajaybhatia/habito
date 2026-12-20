import Foundation

struct StarterTemplate: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let accessibilityIdentifier: String
    let draft: HabitDraft

    static let all: [StarterTemplate] = [
        StarterTemplate(
            id: "drink-water",
            title: "Drink water",
            subtitle: "Daily · 2,000 ml (+250 ml)",
            accessibilityIdentifier: "today.template.drinkWater",
            draft: HabitDraft(
                name: "Drink water",
                iconName: HabitIcon.drop.rawValue,
                colorName: HabitColor.teal.rawValue,
                kind: .quantity,
                schedule: .daily,
                quantityTarget: 2000,
                quantityUnit: "ml",
                quantityIncrement: 250
            )
        ),
        StarterTemplate(
            id: "read",
            title: "Read 10 minutes",
            subtitle: "Daily · 10 min (+5 min)",
            accessibilityIdentifier: "today.template.read",
            draft: HabitDraft(
                name: "Read 10 minutes",
                iconName: HabitIcon.book.rawValue,
                colorName: HabitColor.indigo.rawValue,
                kind: .quantity,
                schedule: .daily,
                quantityTarget: 10,
                quantityUnit: "min",
                quantityIncrement: 5
            )
        ),
        StarterTemplate(
            id: "walk",
            title: "Walk 20 minutes",
            subtitle: "Daily · 20 min (+5 min)",
            accessibilityIdentifier: "today.template.walk",
            draft: HabitDraft(
                name: "Walk 20 minutes",
                iconName: HabitIcon.figureWalk.rawValue,
                colorName: HabitColor.forest.rawValue,
                kind: .quantity,
                schedule: .daily,
                quantityTarget: 20,
                quantityUnit: "min",
                quantityIncrement: 5
            )
        ),
        StarterTemplate(
            id: "quit-smoking",
            title: "Quit smoking",
            subtitle: "Daily · Quit tracking",
            accessibilityIdentifier: "today.template.quitSmoking",
            draft: HabitDraft(
                name: "Quit smoking",
                iconName: HabitIcon.lungs.rawValue,
                colorName: HabitColor.coral.rawValue,
                kind: .quit,
                schedule: .daily
            )
        ),
    ]
}

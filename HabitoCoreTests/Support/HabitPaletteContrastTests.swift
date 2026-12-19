import Testing

struct HabitPaletteContrastTests {
    private static let minimumBodyTextContrast = 4.5
    private static let backgrounds: [(name: String, pair: PalettePair)] = [
        (name: "background", pair: SemanticPalette.background),
        (name: "surface", pair: SemanticPalette.surface),
        (name: "iosGroupedBackground", pair: PalettePair(light: RGBColor(hex: 0xF2F2F7), dark: RGBColor(hex: 0x000000))),
        (name: "iosSecondaryGroupedBackground", pair: PalettePair(light: RGBColor(hex: 0xFFFFFF), dark: RGBColor(hex: 0x1C1C1E))),
    ]

    @Test func paletteHasEightUniqueNamedColors() {
        #expect(HabitColor.allCases.count == 8)
        #expect(Set(HabitColor.allCases.map(\.rawValue)).count == 8)
    }

    @Test func semanticTokensMeetWCAGAAContrastInLightAndDark() {
        let foregrounds = [
            (name: "textPrimary", pair: SemanticPalette.textPrimary),
            (name: "textSecondary", pair: SemanticPalette.textSecondary),
            (name: "accent", pair: SemanticPalette.accent),
        ]

        for fg in foregrounds {
            for bg in Self.backgrounds {
                let lightRatio = fg.pair.light.contrastRatio(with: bg.pair.light)
                let darkRatio = fg.pair.dark.contrastRatio(with: bg.pair.dark)
                #expect(
                    lightRatio >= Self.minimumBodyTextContrast,
                    "Light \(fg.name) on \(bg.name) contrast \(lightRatio) < 4.5"
                )
                #expect(
                    darkRatio >= Self.minimumBodyTextContrast,
                    "Dark \(fg.name) on \(bg.name) contrast \(darkRatio) < 4.5"
                )
            }
        }

        let filledLightRatio = SemanticPalette.accentForeground.light.contrastRatio(with: SemanticPalette.accent.light)
        let filledDarkRatio = SemanticPalette.accentForeground.dark.contrastRatio(with: SemanticPalette.accent.dark)
        #expect(filledLightRatio >= Self.minimumBodyTextContrast, "Light accentForeground on accent \(filledLightRatio) < 4.5")
        #expect(filledDarkRatio >= Self.minimumBodyTextContrast, "Dark accentForeground on accent \(filledDarkRatio) < 4.5")
    }

    @Test(arguments: HabitColor.allCases)
    func habitColorMeetsWCAGAAContrastInLightAndDark(_ habitColor: HabitColor) {
        let fg = habitColor.palettePair

        for bg in Self.backgrounds {
            let lightRatio = fg.light.contrastRatio(with: bg.pair.light)
            let darkRatio = fg.dark.contrastRatio(with: bg.pair.dark)
            #expect(
                lightRatio >= Self.minimumBodyTextContrast,
                "Light \(habitColor.rawValue) on \(bg.name) contrast \(lightRatio) < 4.5"
            )
            #expect(
                darkRatio >= Self.minimumBodyTextContrast,
                "Dark \(habitColor.rawValue) on \(bg.name) contrast \(darkRatio) < 4.5"
            )
        }
    }

    @Test(arguments: HabitColor.allCases)
    func habitColorBadgeMeetsWCAGAAContrastInLightAndDark(_ habitColor: HabitColor) {
        let fg = habitColor.palettePair

        for bg in Self.backgrounds {
            let lightBadgeBg = fg.light.composited(over: bg.pair.light, alpha: SemanticPalette.badgeFillOpacity)
            let darkBadgeBg = fg.dark.composited(over: bg.pair.dark, alpha: SemanticPalette.badgeFillOpacity)
            let lightRatio = fg.light.contrastRatio(with: lightBadgeBg)
            let darkRatio = fg.dark.contrastRatio(with: darkBadgeBg)
            #expect(
                lightRatio >= Self.minimumBodyTextContrast,
                "Light badge \(habitColor.rawValue) on \(bg.name) contrast \(lightRatio) < 4.5"
            )
            #expect(
                darkRatio >= Self.minimumBodyTextContrast,
                "Dark badge \(habitColor.rawValue) on \(bg.name) contrast \(darkRatio) < 4.5"
            )
        }
    }
}

import Foundation

nonisolated struct RGBColor: Sendable, Equatable {
    let red: Double
    let green: Double
    let blue: Double

    init(hex: UInt32) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
    }

    /// WCAG 2.1 relative luminance.
    var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
    }

    /// WCAG 2.1 contrast ratio between two sRGB colors (1.0 to 21.0).
    func contrastRatio(with other: RGBColor) -> Double {
        let l1 = max(relativeLuminance, other.relativeLuminance)
        let l2 = min(relativeLuminance, other.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }

    /// Alpha-composites this color over an opaque background in sRGB space.
    func composited(over background: RGBColor, alpha: Double) -> RGBColor {
        let a = min(max(alpha, 0), 1)
        return RGBColor(
            red: red * a + background.red * (1 - a),
            green: green * a + background.green * (1 - a),
            blue: blue * a + background.blue * (1 - a)
        )
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

nonisolated struct PalettePair: Sendable, Equatable {
    let light: RGBColor
    let dark: RGBColor
}

nonisolated enum SemanticPalette {
    static let badgeFillOpacity: Double = 0.08
    static let background = PalettePair(light: RGBColor(hex: 0xF2F4F4), dark: RGBColor(hex: 0x0E1113))
    static let surface = PalettePair(light: RGBColor(hex: 0xFFFFFF), dark: RGBColor(hex: 0x1A1F22))
    static let textPrimary = PalettePair(light: RGBColor(hex: 0x14181A), dark: RGBColor(hex: 0xF2F5F6))
    static let textSecondary = PalettePair(light: RGBColor(hex: 0x525C62), dark: RGBColor(hex: 0xA3AEB4))
    static let accent = PalettePair(light: RGBColor(hex: 0x0E6B6E), dark: RGBColor(hex: 0x53BFC2))
    static let accentForeground = PalettePair(light: RGBColor(hex: 0xFFFFFF), dark: RGBColor(hex: 0x0E1113))
}

nonisolated enum HabitColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case teal
    case coral
    case amber
    case forest
    case indigo
    case plum
    case slate
    case rose

    var id: String { rawValue }

    var displayName: String {
        rawValue.capitalized
    }

    var palettePair: PalettePair {
        switch self {
        case .teal:
            PalettePair(light: RGBColor(hex: 0x0E6B6E), dark: RGBColor(hex: 0x53BFC2))
        case .coral:
            PalettePair(light: RGBColor(hex: 0xB53E2A), dark: RGBColor(hex: 0xF0836E))
        case .amber:
            PalettePair(light: RGBColor(hex: 0x8F5700), dark: RGBColor(hex: 0xE8AE4C))
        case .forest:
            PalettePair(light: RGBColor(hex: 0x276B45), dark: RGBColor(hex: 0x6BC28F))
        case .indigo:
            PalettePair(light: RGBColor(hex: 0x3354A6), dark: RGBColor(hex: 0x87A6F2))
        case .plum:
            PalettePair(light: RGBColor(hex: 0x7A3B86), dark: RGBColor(hex: 0xCE92DC))
        case .slate:
            PalettePair(light: RGBColor(hex: 0x465866), dark: RGBColor(hex: 0x9CB2C4))
        case .rose:
            PalettePair(light: RGBColor(hex: 0xA32F5A), dark: RGBColor(hex: 0xEB86AB))
        }
    }
}

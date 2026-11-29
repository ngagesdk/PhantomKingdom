/*
 * Colours of the PhantomLink family (purple and lime from the ghost), the
 * same values as the Android app (ui/Theme.kt).
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: 1)
    }
}

struct Palette {
    let primary: Color
    let onPrimary: Color
    let primaryContainer: Color
    let onPrimaryContainer: Color
    let background: Color
    let onBackground: Color
    let surface: Color
    let surfaceLow: Color
    let surfaceLowest: Color
    let onSurface: Color
    let onSurfaceVariant: Color
    let outline: Color
    let outlineVariant: Color
    let error: Color
    let errorContainer: Color
    let onErrorContainer: Color
    // status dots
    let ok: Color
    let busy: Color
    let off: Color
    let bad: Color

    static let light = Palette(
        primary: Color(hex: 0x8A12D6), onPrimary: .white,
        primaryContainer: Color(hex: 0xF1E3FF), onPrimaryContainer: Color(hex: 0x2E0050),
        background: Color(hex: 0xFAF8FD), onBackground: Color(hex: 0x1C1A1F),
        surface: Color(hex: 0xFAF8FD), surfaceLow: .white, surfaceLowest: .white,
        onSurface: Color(hex: 0x1C1A1F), onSurfaceVariant: Color(hex: 0x5D5866),
        outline: Color(hex: 0x8E8796), outlineVariant: Color(hex: 0xE2DCE8),
        error: Color(hex: 0xBA1A1A), errorContainer: Color(hex: 0xFFDAD6), onErrorContainer: Color(hex: 0x410002),
        ok: Color(hex: 0x5E9900), busy: Color(hex: 0xE09A00), off: Color(hex: 0xB9B2C1), bad: Color(hex: 0xD32F2F))

    static let dark = Palette(
        primary: Color(hex: 0xD7A6FF), onPrimary: Color(hex: 0x3D0068),
        primaryContainer: Color(hex: 0x5A1194), onPrimaryContainer: Color(hex: 0xF1E3FF),
        background: Color(hex: 0x131016), onBackground: Color(hex: 0xECE6F0),
        surface: Color(hex: 0x131016), surfaceLow: Color(hex: 0x1C1820), surfaceLowest: Color(hex: 0x0E0C10),
        onSurface: Color(hex: 0xECE6F0), onSurfaceVariant: Color(hex: 0xCBC3D3),
        outline: Color(hex: 0x958E9D), outlineVariant: Color(hex: 0x3A3540),
        error: Color(hex: 0xFFB4AB), errorContainer: Color(hex: 0x93000A), onErrorContainer: Color(hex: 0xFFDAD6),
        ok: Color(hex: 0xB9EE3A), busy: Color(hex: 0xFFC94A), off: Color(hex: 0x5D5866), bad: Color(hex: 0xFF8A80))
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.light
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension ThemeMode {
    /** nil: follow the system. */
    var colorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

/** Applies the theme of the settings: the colour scheme and the matching palette. */
struct PhantomTheme: ViewModifier {
    let mode: ThemeMode
    @Environment(\.colorScheme) var systemScheme

    func body(content: Content) -> some View {
        let dark = (mode.colorScheme ?? systemScheme) == .dark
        let palette = dark ? Palette.dark : Palette.light
        return content
            .environment(\.palette, palette)
            .tint(palette.primary)
            .preferredColorScheme(mode.colorScheme)
    }
}

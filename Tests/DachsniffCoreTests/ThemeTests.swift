import Testing
import Foundation
@testable import DachsniffCore

@Suite struct ThemeSettingsStoreTests {
    private let scratch = ScratchDefaults()

    @Test func defaultsToSystemAppearanceAndTheme() {
        let store = ThemeSettingsStore(defaults: scratch.defaults)
        #expect(store.appearanceMode == .system)
        #expect(store.themeID == .system)
        #expect(store.material == .automatic)
        #expect(store.glass == .standard)
    }

    @Test func roundTripsAcrossInstances() {
        let store = ThemeSettingsStore(defaults: scratch.defaults)
        store.appearanceMode = .dark
        store.themeID = .dachs
        store.material = .liquid

        let reloaded = ThemeSettingsStore(defaults: scratch.defaults)
        #expect(reloaded.appearanceMode == .dark)
        #expect(reloaded.themeID == .dachs)
        #expect(reloaded.material == .liquid)

        reloaded.themeID = .frost
        reloaded.appearanceMode = .light
        #expect(store.themeID == .frost)
        #expect(store.appearanceMode == .light)
        #expect(store.material == .liquid)
        reloaded.material = .solid
        #expect(store.themeID == .frost)
        #expect(store.material == .solid)
    }

    @Test func unknownStoredValuesFallBackToDefaults() {
        scratch.defaults.set("sepia", forKey: "appearance.theme")
        scratch.defaults.set("dim", forKey: "appearance.mode")
        scratch.defaults.set("unknown", forKey: "appearance.material")
        let store = ThemeSettingsStore(defaults: scratch.defaults)
        #expect(store.themeID == .system)
        #expect(store.appearanceMode == .system)
        #expect(store.material == .automatic)

        scratch.defaults.set(42, forKey: "appearance.theme")
        #expect(store.themeID == .system)
    }

    @Test func glassAdjustmentsSurviveThemeAndMaterialChanges() {
        let store = ThemeSettingsStore(defaults: scratch.defaults)
        let choice = GlassAppearance(transparency: 78, tint: 12)
        store.glass = choice
        store.material = .solid
        store.themeID = .forest
        let reloaded = ThemeSettingsStore(defaults: scratch.defaults)
        reloaded.material = .liquid
        #expect(reloaded.glass == choice)
        reloaded.glass = .standard
        #expect(store.glass == .standard)
        #expect(store.themeID == .forest)
        #expect(store.material == .liquid)
    }

    @Test func invalidAdjustmentsAreBoundedIndependently() {
        let store = ThemeSettingsStore(defaults: scratch.defaults)
        scratch.defaults.set(["transparency": "missing", "tint": 101] as [String: Any], forKey: "appearance.glass")
        #expect(store.glass.transparency == GlassAppearance.standard.transparency)
        #expect(store.glass.tint == 100)
        let opaque = GlassAppearance(transparency: -1, tint: -10)
        let clear = GlassAppearance(transparency: 101, tint: 110)
        #expect(opaque.backgroundOpacity == 1)
        #expect(clear.backgroundOpacity == 0)
        for dark in [false, true] {
            #expect(opaque.tintOpacity(isDark: dark) == 0)
            #expect(clear.tintOpacity(isDark: dark) <= 0.25)
            #expect(clear.tintOpacity(isDark: dark) > GlassAppearance.standard.tintOpacity(isDark: dark))
        }
    }

    @Test func materialRespectsThemeDefaultsAndAccessibility() {
        for id in ThemeID.allCases {
            #expect(ThemeMaterial.automatic.usesLiquid(for: id, reduceTransparency: false) == (id == .glass))
            #expect(ThemeMaterial.liquid.usesLiquid(for: id, reduceTransparency: false))
            #expect(!ThemeMaterial.solid.usesLiquid(for: id, reduceTransparency: false))
            for material in ThemeMaterial.allCases {
                #expect(!material.usesLiquid(for: id, reduceTransparency: true))
            }
        }
    }
}

@Suite struct ThemePaletteTests {
    private var palettes: [(ThemeID, ThemePalette)] {
        ThemeID.allCases.compactMap { id in id.palette.map { (id, $0) } }
    }

    @Test func everyThemeButSystemHasAPalette() {
        #expect(ThemeID.system.palette == nil)
        #expect(palettes.count == ThemeID.allCases.count - 1)
        for id in ThemeID.allCases {
            #expect(!id.title.isEmpty)
        }
    }

    @Test func palettesAreDistinctAndOpaque() {
        let all = palettes.map(\.1)
        for (index, palette) in all.enumerated() {
            for other in all[(index + 1)...] {
                #expect(palette != other)
            }
            for role in ThemeRole.allCases {
                #expect(palette[role].light.alpha == 1)
                #expect(palette[role].dark.alpha == 1)
            }
        }
    }

    /// 라이트 바탕에는 검은 글자, 다크 바탕에는 흰 글자가 충분히 읽혀야 한다(보조 글자도 읽히도록 여유 있게).
    @Test func textIsReadableOnEverySurface() {
        let backgrounds: [ThemeRole] = [.chrome, .surface, .content, .sidebar, .field]
        for (id, palette) in palettes {
            for role in backgrounds {
                let light = palette[role].light
                let dark = palette[role].dark
                #expect(light.contrastRatio(with: .black) >= 12, "\(id) \(role) 라이트")
                #expect(dark.contrastRatio(with: .white) >= 12, "\(id) \(role) 다크")
                #expect(light.relativeLuminance > 0.5, "\(id) \(role) 라이트가 어둡다")
                #expect(dark.relativeLuminance < 0.05, "\(id) \(role) 다크가 밝다")
            }
        }
    }

    /// 강조색 위의 흰 글자(선택한 행)와, 탭 막대·위쪽 줄 위의 강조 표시가 보여야 한다.
    @Test func accentWorksForSelectionAndIndicators() {
        for (id, palette) in palettes {
            for isDark in [false, true] {
                let accent = palette.accent.color(isDark: isDark)
                #expect(accent.contrastRatio(with: .white) >= 4.5, "\(id) 강조 위 흰 글자 \(isDark)")
                #expect(accent.contrastRatio(with: palette.chrome.color(isDark: isDark)) >= 3, "\(id) 탭 막대 위 강조 \(isDark)")
                #expect(accent.contrastRatio(with: palette.surface.color(isDark: isDark)) >= 3, "\(id) 위쪽 줄 위 강조 \(isDark)")
            }
        }
    }

    @Test func smallSymbolsStandOutOnThemedSurfaces() {
        for (id, palette) in palettes {
            for role in [ThemeRole.chrome, .surface, .sidebar, .field] {
                #expect(palette.indicator.dark.contrastRatio(with: palette[role].dark) >= 5, "\(id) \(role) 다크 기호")
                #expect(palette.indicator.light.contrastRatio(with: palette[role].light) >= 3, "\(id) \(role) 라이트 기호")
            }
        }
    }

    /// 탭 막대가 위쪽 줄과 구분되고, 구분선이 바탕에서 보여야 한다.
    @Test func layersAreDistinguishable() {
        for (id, palette) in palettes {
            for isDark in [false, true] {
                let surface = palette.surface.color(isDark: isDark)
                #expect(palette.chrome.color(isDark: isDark).contrastRatio(with: surface) >= 1.08, "\(id) 탭 막대 \(isDark)")
                #expect(palette.separator.color(isDark: isDark).contrastRatio(with: surface) >= 1.2, "\(id) 구분선 \(isDark)")
                // 탭 막대는 위쪽 줄보다 어둡다(선택된 탭이 떠 보이게).
                #expect(palette.chrome.color(isDark: isDark).relativeLuminance < surface.relativeLuminance, "\(id) 탭 막대 밝기 \(isDark)")
            }
        }
    }

    @Test func hexAndContrastMath() {
        let color = RGBAColor(hex: 0xFF8000)
        #expect(color.red == 1)
        #expect(abs(color.green - 128.0 / 255) < 0.0001)
        #expect(color.blue == 0)
        #expect(abs(RGBAColor.white.contrastRatio(with: .black) - 21) < 0.001)
        #expect(RGBAColor.white.contrastRatio(with: .white) == 1)
    }
}

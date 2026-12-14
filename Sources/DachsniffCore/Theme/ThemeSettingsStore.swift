import Foundation

/// 외관(시스템·라이트·다크), 테마와 재질 설정. 저장 위치(UserDefaults)를 주입받는다.
///
/// 저장된 값을 모르면(없거나 다음 버전에서 없앤 테마) 기본값(시스템, 기본 테마)으로 본다.
public final class ThemeSettingsStore {
    private static let appearanceKey = "appearance.mode"
    private static let themeKey = "appearance.theme"
    private static let materialKey = "appearance.material"
    private static let glassKey = "appearance.glass"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    public var appearanceMode: AppearanceMode {
        get { defaults.string(forKey: Self.appearanceKey).flatMap(AppearanceMode.init(rawValue:)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Self.appearanceKey) }
    }

    public var themeID: ThemeID {
        get { defaults.string(forKey: Self.themeKey).flatMap(ThemeID.init(rawValue:)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Self.themeKey) }
    }

    public var material: ThemeMaterial {
        get { defaults.string(forKey: Self.materialKey).flatMap(ThemeMaterial.init(rawValue:)) ?? .automatic }
        set { defaults.set(newValue.rawValue, forKey: Self.materialKey) }
    }

    public var glass: GlassAppearance {
        get {
            let values = defaults.dictionary(forKey: Self.glassKey)
            return GlassAppearance(
                transparency: values?["transparency"] as? Int ?? GlassAppearance.standard.transparency,
                tint: values?["tint"] as? Int ?? GlassAppearance.standard.tint)
        }
        set {
            defaults.set(["transparency": newValue.transparency, "tint": newValue.tint], forKey: Self.glassKey)
        }
    }
}

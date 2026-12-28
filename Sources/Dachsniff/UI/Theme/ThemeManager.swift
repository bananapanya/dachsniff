import AppKit
import DachsniffCore

/// 앱에 하나인 외관(시스템·라이트·다크), 테마와 재질. 설정은 `ThemeSettingsStore`(UserDefaults)에 둔다.
///
/// 색은 역할별 동적 `NSColor`(`Theme`)로 내준다. 그 색은 그릴 때마다 지금 테마와 뷰의 밝기로 풀리므로,
/// 테마를 바꾸면 열린 창을 모두 다시 그리기만 하면 된다(`didChangeNotification`도 보낸다).
/// 바탕을 그리는 방식 자체가 바뀌는 뷰(사이드바의 반투명 바탕 등)는 알림을 받아 스스로 바꾼다.
final class ThemeManager: NSObject {
    static let shared = ThemeManager()

    /// 외관이나 테마가 바뀐 뒤 보낸다.
    static let didChangeNotification = Notification.Name("local.dachsniff.ThemeManager.didChange")
    /// 슬라이더 조작은 유리 바탕에만 알린다. 파일 목록과 아이콘을 매번 다시 그리지 않는다.
    static let glassDidChangeNotification = Notification.Name("local.dachsniff.ThemeManager.glassDidChange")

    private var accessibilityObservation: NotificationObservation?
    private let store: ThemeSettingsStore
    /// 지금 테마의 팔레트. 기본 테마는 nil(시스템 색).
    private(set) var palette: ThemePalette?

    init(store: ThemeSettingsStore = ThemeSettingsStore(defaults: AppStorage.defaults)) {
        self.store = store
        themeID = store.themeID
        material = store.material
        glass = store.glass
        palette = themeID.palette
        super.init()
        accessibilityObservation = NotificationObservation(
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil,
            center: NSWorkspace.shared.notificationCenter
        ) { [weak self] in
            self?.didChange()
        }
    }

    // MARK: - 설정

    var appearanceMode: AppearanceMode {
        get { store.appearanceMode }
        set {
            guard newValue != store.appearanceMode else { return }
            store.appearanceMode = newValue
            applyAppearance()
            didChange()
        }
    }

    var themeID: ThemeID {
        didSet {
            guard themeID != oldValue else { return }
            store.themeID = themeID
            palette = themeID.palette
            didChange()
        }
    }

    /// 시스템 색이 아닌 테마인지. 사이드바 반투명 바탕, 목록 줄무늬처럼 시스템이 그리는 것을 대신 그릴지 정한다.
    var isCustom: Bool { palette != nil }

    var material: ThemeMaterial {
        didSet {
            guard material != oldValue else { return }
            store.material = material
            didChange()
        }
    }

    var usesGlassMaterial: Bool {
        material.usesLiquid(for: themeID, reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
    }

    var glass: GlassAppearance {
        didSet {
            guard glass != oldValue else { return }
            store.glass = glass
            NotificationCenter.default.post(name: Self.glassDidChangeNotification, object: self)
        }
    }

    var usesTranslucentSidebar: Bool {
        usesGlassMaterial || (material == .automatic && !isCustom && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
    }

    /// 저장된 외관을 앱에 적용한다. 시작할 때 한 번 부른다(스냅샷 모드는 `DACHSNIFF_SNAPSHOT_APPEARANCE`가 정한다).
    func applyAppearance() {
        switch store.appearanceMode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func didChange() {
        for window in NSApp.windows {
            // 제목 줄은 내용 뷰 밖에서 창 바탕색으로 그려진다. 창 틀부터 다시 그린다.
            if let content = window.contentView { Self.invalidate(content.superview ?? content) }
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    /// 동적 색은 그릴 때 풀리므로 다시 그리기만 하면 새 테마가 된다.
    private static func invalidate(_ view: NSView) {
        view.needsDisplay = true
        view.subviews.forEach(invalidate)
    }

    // MARK: - 색

    private var colors: [ThemeRole: NSColor] = [:]

    /// 역할의 동적 색. 라이트·다크와 테마가 바뀌면 그릴 때 따라 바뀐다.
    func color(_ role: ThemeRole) -> NSColor {
        if let color = colors[role] { return color }
        // 팔레트는 바꿀 때만 고쳐 두므로 그릴 때마다 저장소를 읽지 않는다.
        let color = Theme.dynamic("theme.\(role.rawValue)") { isDark, palette in
            palette.map { NSColor($0[role].color(isDark: isDark)) } ?? Self.systemColor(role, isDark: isDark)
        }
        colors[role] = color
        return color
    }

    /// 테마 하나의 역할 색(설정 창의 견본처럼 지금 테마가 아닌 테마를 그릴 때). 시스템 색은 그리는 외관으로 풀린다.
    static func color(_ role: ThemeRole, of theme: ThemeID, isDark: Bool) -> NSColor {
        theme.palette.map { NSColor($0[role].color(isDark: isDark)) } ?? systemColor(role, isDark: isDark)
    }

    /// 기본 테마의 창 바탕. macOS 26 SDK부터 `windowBackgroundColor`가 목록 바탕(`controlBackgroundColor`)과 같아져
    /// 선택된 탭과 입력란이 바탕에 묻힌다. 어느 SDK로 만들어도 층이 구분되게 그 전의 값을 쓴다.
    private static func windowSurface(isDark: Bool) -> NSColor {
        NSColor(srgbRed: isDark ? 0.196 : 0.925, green: isDark ? 0.196 : 0.925, blue: isDark ? 0.196 : 0.925, alpha: 1)
    }

    /// 기본 테마의 색. 창 바탕 말고는 시스템 색 그대로다.
    private static func systemColor(_ role: ThemeRole, isDark: Bool) -> NSColor {
        switch role {
        case .chrome:
            // 탭 막대는 창 바탕보다 조금 어둡게 해서 선택된 탭이 떠 보이게 한다.
            let surface = windowSurface(isDark: isDark)
            return surface.blended(withFraction: isDark ? 0.3 : 0.06, of: .black) ?? surface
        case .surface, .sidebar: return windowSurface(isDark: isDark)
        case .content: return .controlBackgroundColor
        case .accent: return .controlAccentColor
        case .separator: return .separatorColor
        case .field: return .textBackgroundColor
        }
    }
}

// MARK: - 메뉴

extension ThemeManager: NSMenuItemValidation {
    @objc func selectTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = ThemeID(rawValue: raw) else { return }
        themeID = id
    }

    @objc func selectAppearanceMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = AppearanceMode(rawValue: raw) else { return }
        appearanceMode = mode
    }

    @objc func selectMaterial(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = ThemeMaterial(rawValue: raw) else { return }
        material = choice
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let raw = menuItem.representedObject as? String
        switch menuItem.action {
        case #selector(selectTheme(_:)): menuItem.state = raw == themeID.rawValue ? .on : .off
        case #selector(selectAppearanceMode(_:)): menuItem.state = raw == appearanceMode.rawValue ? .on : .off
        case #selector(selectMaterial(_:)): menuItem.state = raw == material.rawValue ? .on : .off
        default: break
        }
        return true
    }
}

extension NSColor {
    convenience init(_ color: RGBAColor) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }
}

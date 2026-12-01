import Foundation

/// 컬럼 구성을 `UserDefaults`에 저장하고 복원한다. 저장 위치는 주입받는다.
public struct ColumnLayoutStore {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults, key: String = "listColumnLayout") {
        self.defaults = defaults
        self.key = key
    }

    /// 저장된 구성. 없거나 읽을 수 없으면 기본 구성.
    public func load() -> ColumnLayout {
        guard let data = defaults.data(forKey: key),
              let layout = try? JSONDecoder().decode(ColumnLayout.self, from: data) else { return .standard }
        return layout
    }

    public func save(_ layout: ColumnLayout) {
        guard let data = try? JSONEncoder().encode(layout) else { return }
        defaults.set(data, forKey: key)
    }
}

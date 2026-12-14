import Foundation

public struct SmartFolder: Codable, Equatable {
    public let id: UUID
    public let name: String
    public let text: String
    public let folder: URL?
    public let includesContent: Bool
    public let tag: FinderTag?

    public init?(name: String, request: PaneSearchRequest) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !request.isEmpty else { return nil }
        self.id = UUID()
        self.name = title
        text = request.text
        tag = request.tag
        includesContent = request.includesContent
        if case .folder(let url) = request.scope { folder = url } else { folder = nil }
    }
}

/// 앱이 직접 연 파일과 방문한 폴더만 기록한다. 검색 결과 목록은 저장하지 않는다.
public final class BrowserLibrary {
    private let defaults: UserDefaults
    private let smartKey = "browser.smartFolders"
    private let changes = ObserverList<Void>()
    public private(set) var smartFolders: [SmartFolder]

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        let data = defaults.data(forKey: smartKey) ?? Data()
        smartFolders = (try? JSONDecoder().decode([SmartFolder].self, from: data)) ?? []
    }

    public func observeSmartFolders(_ action: @escaping () -> Void) -> Observation {
        changes.add { _ in action() }
    }

    public func save(_ smartFolder: SmartFolder) {
        smartFolders.append(smartFolder)
        persist()
    }

    public func remove(_ smartFolder: SmartFolder) {
        smartFolders.removeAll { $0.id == smartFolder.id }
        persist()
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(smartFolders), forKey: smartKey)
        changes.notify(())
    }

    /// 경로만 저장한다. 매번 사용자가 관리하는 원본의 최신 내용으로 만든다.
    public var templates: [URL] {
        (defaults.stringArray(forKey: "browser.templates") ?? []).map { URL(fileURLWithPath: $0, isDirectory: false) }
    }

    public func setTemplate(_ url: URL, registered: Bool) {
        guard url.isFileURL else { return }
        var current = templates.filter { ItemListDiff.key(for: $0) != ItemListDiff.key(for: url) }
        if registered { current.append(url) }
        defaults.set(current.map(\.path), forKey: "browser.templates")
    }

    public enum Recent: String, CaseIterable {
        case files = "browser.recentFiles"
        case folders = "browser.recentFolders"
    }

    public func recent(_ kind: Recent) -> [URL] {
        (defaults.stringArray(forKey: kind.rawValue) ?? []).map { URL(fileURLWithPath: $0, isDirectory: kind == .folders) }
    }

    public func remember(_ url: URL, as kind: Recent) {
        guard url.isFileURL else { return }
        let path = url.standardizedFileURL.path
        var paths = defaults.stringArray(forKey: kind.rawValue) ?? []
        guard paths.first != path else { return }
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        defaults.set(Array(paths.prefix(50)), forKey: kind.rawValue)
    }

    public func clearRecent() {
        for kind in Recent.allCases { defaults.removeObject(forKey: kind.rawValue) }
    }
}

/// 창마다 따로 둔다. 칸이 이미 사라졌으면 활성 칸에 연다.
public struct ClosedTabs {
    private struct Entry {
        let paneID: UUID
        let position: Int
        let url: URL
    }

    private var stack: [Entry] = []
    public var isEmpty: Bool { stack.isEmpty }
    public init() {}

    public mutating func remember(_ tab: UUID, in layout: PaneLayout) {
        guard let pane = layout.pane(containingTab: tab), let index = pane.tabs.firstIndex(where: { $0.id == tab }) else { return }
        stack.append(Entry(paneID: pane.id, position: index, url: pane.tabs[index].url))
        if stack.count > 32 { stack.removeFirst() }
    }

    public mutating func reopen(in layout: inout PaneLayout) {
        guard let entry = stack.popLast() else { return }
        let pane = layout.pane(id: entry.paneID)?.id ?? layout.activePaneID
        guard let id = layout.addTab(url: entry.url, toPane: pane) else { return }
        layout.moveTab(id, toPane: pane, at: entry.position)
        layout.activatePane(pane)
    }
}

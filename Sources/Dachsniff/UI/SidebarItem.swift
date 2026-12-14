import AppKit
import DachsniffCore

/// 사이드바의 묶음.
enum SidebarSection {
    case favorites, locations, smartFolders, tags

    var title: String {
        switch self {
        case .favorites: return "즐겨찾기"
        case .locations: return "위치"
        case .smartFolders: return "스마트 폴더"
        case .tags: return "태그"
        }
    }
}

/// 사이드바 행 하나. `NSOutlineView`는 항목을 객체 동일성으로 구분하므로 클래스로 둔다.
final class SidebarItem {
    enum Kind {
        case group(SidebarSection)
        case favorite(URL)
        case volume(VolumeInfo)
        /// 색 태그와 사용자 태그. 누르면 그 태그가 붙은 항목을 검색 결과로 보여 준다.
        case tag(FinderTag)
        case shortcut(BrowserShortcut)
    }

    let kind: Kind
    let title: String
    /// 즐겨찾기 폴더가 사라졌는지. 아직 읽지 못했으면 있다고 본다.
    let isMissing: Bool
    /// 백그라운드에서 읽은 아이콘. 아직 없으면 일반 폴더 아이콘을 그린다(사라진 폴더도 그 아이콘이다).
    private let resolvedIcon: NSImage?

    init(group: SidebarSection) {
        kind = .group(group)
        title = group.title
        isMissing = false
        resolvedIcon = nil
    }

    /// `info`는 `FolderDisplayCache`가 읽어 둔 정보. 없으면(읽는 중이거나 멈춤) 마지막 경로 요소와 일반 폴더 아이콘으로 그린다.
    /// 메인 스레드에서 디스크·LaunchServices를 부르지 않는다(동의를 기다리는 폴더에서 1분 넘게 멈춘다).
    init(favorite url: URL, info: FolderDisplayCache.Info?) {
        kind = .favorite(url)
        isMissing = info.map { !$0.exists } ?? false
        title = info?.name ?? url.lastPathComponent
        resolvedIcon = info?.icon
    }

    /// 이름은 볼륨 목록이 백그라운드에서 읽어 둔 것을 쓴다. 아이콘은 `info`(없으면 일반 폴더 아이콘).
    init(volume: VolumeInfo, info: FolderDisplayCache.Info?) {
        kind = .volume(volume)
        title = volume.name
        isMissing = false
        resolvedIcon = info?.icon
    }

    init(shortcut: BrowserShortcut) {
        kind = .shortcut(shortcut)
        title = shortcut.title
        isMissing = false
        resolvedIcon = NSImage(systemSymbolName: shortcut.symbol, accessibilityDescription: title)
    }

    init(tag: FinderTag) {
        kind = .tag(tag)
        title = tag.name
        isMissing = false
        resolvedIcon = nil
    }

    /// 꺼낼 수 있는 볼륨이면 그 볼륨(행 끝에 꺼내기 단추).
    var ejectableVolume: VolumeInfo? {
        if case .volume(let volume) = kind, volume.canEject { return volume }
        return nil
    }

    var tag: FinderTag? {
        if case .tag(let tag) = kind { return tag }
        return nil
    }

    var isGroup: Bool {
        if case .group = kind { return true }
        return false
    }

    var isFavorite: Bool {
        if case .favorite = kind { return true }
        return false
    }

    /// 선택했을 때 열 위치. 묶음은 nil.
    var url: URL? {
        switch kind {
        case .group: return nil
        case .favorite(let url): return url
        case .volume(let volume): return volume.url
        case .tag, .shortcut: return nil
        }
    }

    /// 경로 비교용 키. 표준화된 경로로 비교한다.
    var pathKey: String? {
        url?.standardizedFileURL.path
    }

    lazy var icon: NSImage? = {
        if case .shortcut = kind { return resolvedIcon }
        if let tag { return Self.tagIcon(tag.color) }
        guard url != nil else { return nil }
        return resolvedIcon ?? FolderDisplayCache.placeholderIcon
    }()

    var toolTip: String? {
        if let tag { return "“\(tag.name)” 태그가 붙은 항목 보기" }
        guard let url else { return nil }
        return isMissing ? "폴더를 찾을 수 없습니다: \(url.path)" : url.path
    }
}

// MARK: - 태그 아이콘

extension SidebarItem {
    /// 사이드바 행의 태그 색 동그라미(Finder와 같다). 16×16 칸 가운데에 작게 그린다.
    static func tagIcon(_ color: TagColor) -> NSImage {
        let dot = color.dotImage(diameter: 10)
        return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            dot.draw(in: NSRect(x: rect.midX - 5, y: rect.midY - 5, width: 10, height: 10))
            return true
        }
    }
}

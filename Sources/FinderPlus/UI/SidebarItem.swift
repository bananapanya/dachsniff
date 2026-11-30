import AppKit
import UniformTypeIdentifiers
import FinderPlusCore

/// 사이드바의 묶음.
enum SidebarSection {
    case favorites, locations, tags

    var title: String {
        switch self {
        case .favorites: return "즐겨찾기"
        case .locations: return "위치"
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
    }

    let kind: Kind
    let title: String
    /// 즐겨찾기 폴더가 사라졌는지. 만들 때 한 번 확인한다.
    let isMissing: Bool

    init(group: SidebarSection) {
        kind = .group(group)
        title = group.title
        isMissing = false
    }

    init(favorite url: URL) {
        kind = .favorite(url)
        var isDirectory: ObjCBool = false
        isMissing = !(FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue)
        title = isMissing ? url.lastPathComponent : FileManager.default.displayName(atPath: url.path)
    }

    init(volume: VolumeInfo) {
        kind = .volume(volume)
        title = volume.name
        isMissing = false
    }

    init(tag: FinderTag) {
        kind = .tag(tag)
        title = tag.name
        isMissing = false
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
        case .tag: return nil
        }
    }

    /// 경로 비교용 키. 표준화된 경로로 비교한다.
    var pathKey: String? {
        url?.standardizedFileURL.path
    }

    lazy var icon: NSImage? = {
        if let tag { return Self.tagIcon(tag.color) }
        guard let url else { return nil }
        // 사라진 폴더는 일반 폴더 아이콘으로 그린다(경로로 물으면 문서 아이콘이 나온다).
        return isMissing ? NSWorkspace.shared.icon(for: .folder) : NSWorkspace.shared.icon(forFile: url.path)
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

import AppKit
import FinderPlusCore

// MARK: - 태그 묶음
//
// 표준 색 태그 7개 뒤에 사용자 태그(`TagCenter.customTags`, 새 이름으로 태그를 붙이면 기억된다)를 보여 준다.
// 사용자 태그 목록이 바뀌면 다시 그린다. 행을 누르면 `onSelectTag`로 알리고, 창이 활성 칸에 검색 결과로 보여 준다.

extension SidebarViewController {
    func makeTagItems() -> [SidebarItem] {
        tagCenter.knownTags.map(SidebarItem.init(tag:))
    }

    /// 확인용(스냅샷): 묶음마다 행 제목. 꺼낼 수 있는 볼륨은 "⏏", 태그는 색 이름을 붙인다.
    var outlineSummary: [String] {
        [favoritesGroup, locationsGroup, tagsGroup].map { group in
            let rows: [SidebarItem]
            if group === favoritesGroup { rows = favoriteItems } else if group === locationsGroup { rows = volumeItems } else { rows = tagItems }
            let titles = rows.map { row -> String in
                if row.ejectableVolume != nil { return row.title + " ⏏" }
                if let tag = row.tag, tag.color != .none { return "\(row.title)(\(tag.color))" }
                return row.title
            }
            return "\(group.title): \(titles.joined(separator: ", "))"
        }
    }
}

import AppKit
import FinderPlusCore

// MARK: - 보기 메뉴
//
// 보기 방식(⌘1–⌘4), 정렬 기준, 그룹, 미리보기 패널(⇧⌘P), 아이콘 크기(⌘+ / ⌘−), 보기 옵션(⌘J).
// 모두 지금 폴더의 보기 설정을 바꾸고 그 폴더에 기억한다(`changeViewSettings`). 체크 표시는 메뉴 검사에서 맞춘다.
// 메뉴 항목의 값: 보기 방식은 `tag`(`BrowserToolbar.modeOrder`의 순서 + 1), 정렬 키·그룹은 `representedObject`(원시값),
// 정렬 순서는 `tag`(0 오름차순, 1 내림차순).

extension BrowserViewController {
    @objc func selectViewMode(_ sender: Any?) {
        guard let mode = Self.mode(forTag: (sender as? NSMenuItem)?.tag) else { return }
        changeViewSettings { $0.mode = mode }
    }

    @objc func selectSortKey(_ sender: Any?) {
        guard let raw = (sender as? NSMenuItem)?.representedObject as? String, let key = SortKey(rawValue: raw) else { return }
        changeViewSettings { $0.setSort(key, ascending: $0.sortKey == key ? $0.sortAscending : Self.naturalAscending(key)) }
    }

    @objc func selectSortOrder(_ sender: Any?) {
        guard let tag = (sender as? NSMenuItem)?.tag else { return }
        changeViewSettings { $0.setSort($0.sortKey, ascending: tag == 0) }
    }

    @objc func selectGrouping(_ sender: Any?) {
        guard let raw = (sender as? NSMenuItem)?.representedObject as? String, let grouping = Grouping(rawValue: raw) else { return }
        changeViewSettings { $0.grouping = grouping }
    }

    /// ⇧⌘P. 컬럼 보기에서는 미리보기 컬럼, 그 밖에서는 칸 오른쪽의 미리보기 패널을 켜고 끈다.
    @objc func togglePreviewPane(_ sender: Any?) {
        changeViewSettings { $0.showsPreview.toggle() }
    }

    @objc func increaseIconSize(_ sender: Any?) {
        stepIconSize(larger: true)
    }

    @objc func decreaseIconSize(_ sender: Any?) {
        stepIconSize(larger: false)
    }

    /// ⌘J. 보기 옵션 패널을 이 탭의 폴더에 맞춰 띄우거나 닫는다.
    @objc func toggleViewOptions(_ sender: Any?) {
        ViewOptionsCoordinator.shared.toggle(for: self)
    }

    private func stepIconSize(larger: Bool) {
        guard let size = ViewModeSwitch.steppedIconSize(from: viewSettings.iconSize, larger: larger) else { return }
        changeViewSettings { $0.iconSize = size }
    }

    // MARK: - 메뉴 검사

    /// 보기 메뉴 항목이면 켤지 여부(체크 표시·제목도 맞춘다), 아니면 nil.
    func validateViewCommand(_ menuItem: NSMenuItem) -> Bool? {
        guard let action = menuItem.action else { return nil }
        let settings = viewSettings
        switch action {
        case #selector(selectViewMode(_:)):
            menuItem.state = Self.mode(forTag: menuItem.tag) == settings.mode ? .on : .off
            return true
        case #selector(selectSortKey(_:)):
            menuItem.state = (menuItem.representedObject as? String) == settings.sortKey.rawValue ? .on : .off
            return true
        case #selector(selectSortOrder(_:)):
            menuItem.state = (menuItem.tag == 0) == settings.sortAscending ? .on : .off
            return true
        case #selector(selectGrouping(_:)):
            menuItem.state = (menuItem.representedObject as? String) == settings.grouping.rawValue ? .on : .off
            // 컬럼·갤러리 보기는 묶지 않는다.
            return settings.mode == .list || settings.mode == .icon
        case #selector(togglePreviewPane(_:)):
            menuItem.title = settings.showsPreview ? "미리보기 가리기" : "미리보기 보기"
            return true
        case #selector(increaseIconSize(_:)):
            return settings.mode == .icon && ViewModeSwitch.steppedIconSize(from: settings.iconSize, larger: true) != nil
        case #selector(decreaseIconSize(_:)):
            return settings.mode == .icon && ViewModeSwitch.steppedIconSize(from: settings.iconSize, larger: false) != nil
        case #selector(toggleViewOptions(_:)):
            menuItem.title = ViewOptionsCoordinator.shared.isShown ? "보기 옵션 가리기" : "보기 옵션 보기"
            return true
        default:
            return nil
        }
    }

    private static func mode(forTag tag: Int?) -> ViewMode? {
        guard let tag, BrowserToolbar.modeOrder.indices.contains(tag - 1) else { return nil }
        return BrowserToolbar.modeOrder[tag - 1]
    }

    /// 새 정렬 키의 처음 방향: 이름·종류는 오름차순, 날짜·크기는 큰 것(최근 것)부터(Finder와 같다).
    private static func naturalAscending(_ key: SortKey) -> Bool {
        key == .name || key == .kind
    }
}

import Foundation

/// 분할 트리의 잎. 탭을 하나 이상 가진다.
///
/// 바꾸는 일은 `PaneLayout`을 거친다. 칸이 비는 경우(마지막 탭 닫기·옮기기)를
/// 레이아웃이 함께 처리해야 하기 때문이다.
public struct Pane: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// 비어 있지 않다.
    public internal(set) var tabs: [PaneTab]
    /// 항상 `tabs`의 유효한 인덱스.
    public internal(set) var selectedIndex: Int

    /// 탭 하나로 시작하는 칸.
    public init(id: UUID = UUID(), url: URL) {
        self.init(id: id, tab: PaneTab(url: url))
    }

    /// 탭이 없으면 nil. 선택 인덱스는 범위 안으로 맞춘다.
    public init?(id: UUID = UUID(), tabs: [PaneTab], selectedIndex: Int = 0) {
        guard !tabs.isEmpty else { return nil }
        self.id = id
        self.tabs = tabs
        self.selectedIndex = min(max(selectedIndex, 0), tabs.count - 1)
    }

    init(id: UUID = UUID(), tab: PaneTab) {
        self.id = id
        self.tabs = [tab]
        self.selectedIndex = 0
    }

    public var selectedTab: PaneTab { tabs[selectedIndex] }

    public func index(ofTab tabID: UUID) -> Int? {
        tabs.firstIndex { $0.id == tabID }
    }

    public func containsTab(_ tabID: UUID) -> Bool {
        index(ofTab: tabID) != nil
    }

    // MARK: - 내부 조작 (PaneLayout만 호출)

    /// 선택된 탭 바로 뒤에 넣는다.
    mutating func insertAfterSelection(_ tab: PaneTab, select: Bool) {
        insert(tab, at: selectedIndex + 1, select: select)
    }

    /// `index`는 0...tabs.count 범위로 맞춘다.
    mutating func insert(_ tab: PaneTab, at index: Int, select: Bool) {
        let target = min(max(index, 0), tabs.count)
        tabs.insert(tab, at: target)
        if select {
            selectedIndex = target
        } else if target <= selectedIndex {
            selectedIndex += 1
        }
    }

    /// 탭을 뺀다. 선택된 탭을 빼면 오른쪽 이웃을, 없으면 왼쪽 이웃을 고른다.
    /// 마지막 탭을 빼면 빈 칸이 되며, 호출 측이 곧바로 칸을 닫아야 한다.
    @discardableResult
    mutating func removeTab(at index: Int) -> PaneTab {
        let removed = tabs.remove(at: index)
        if tabs.isEmpty {
            selectedIndex = 0
        } else if index < selectedIndex {
            selectedIndex -= 1
        } else if index == selectedIndex {
            selectedIndex = min(index, tabs.count - 1)
        }
        return removed
    }

    /// 칸 안에서 순서를 바꾼다. `destination`은 옮긴 뒤의 최종 인덱스다. 선택된 탭은 그대로 유지한다.
    mutating func moveTab(from source: Int, to destination: Int) {
        let selectedID = selectedTab.id
        let tab = tabs.remove(at: source)
        tabs.insert(tab, at: min(max(destination, 0), tabs.count))
        selectedIndex = index(ofTab: selectedID) ?? 0
    }

    mutating func selectTab(at index: Int) {
        selectedIndex = min(max(index, 0), tabs.count - 1)
    }
}

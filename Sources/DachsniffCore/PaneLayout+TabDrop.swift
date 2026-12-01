import Foundation

// 탭을 칸의 내용 영역에 끌어 놓을 때(`PaneDropZone`). 같은 창의 탭만 다룬다.
// 다른 창에서 온 탭은 `PaneLayout+Transfer.swift`의 `insertTab(_:onPane:zone:)`로 받는다.

extension PaneLayout {
    /// 이 창의 탭을 칸 `paneID`의 `zone`에 놓을 수 있는지. 놓아도 의미가 없으면 false다:
    /// 자기 칸의 가운데, 그리고 칸의 유일한 탭을 자기 칸의 가장자리에 놓는 경우.
    /// 탭 문맥 메뉴의 "분할해 옮기기"도 자기 칸의 가장자리로 이 검사를 쓴다.
    public func canDropTab(_ tabID: UUID, onPane paneID: UUID, zone: PaneDropZone) -> Bool {
        guard let source = pane(containingTab: tabID), pane(id: paneID) != nil else { return false }
        guard source.id == paneID else { return true }
        return zone != .center && source.tabs.count > 1
    }

    /// 탭을 칸의 내용 영역에 놓는다. 가장자리면 그쪽에 탭 하나짜리 새 칸을 만들고(`splitPane(_:movingTab:)`),
    /// 가운데면 그 칸의 끝에 넣는다. 어느 쪽이든 탭이 들어간 칸이 활성이 되고 그 탭이 선택된다.
    /// 원래 칸이 비면 닫힌다. `canDropTab`이 false면 아무것도 바꾸지 않고 false.
    @discardableResult
    public mutating func dropTab(_ tabID: UUID, onPane paneID: UUID, zone: PaneDropZone) -> Bool {
        guard canDropTab(tabID, onPane: paneID, zone: zone), let target = pane(id: paneID) else { return false }
        if let split = zone.split {
            return splitPane(paneID, axis: split.axis, placement: split.placement, movingTab: tabID) != nil
        }
        moveTab(tabID, toPane: paneID, at: target.tabs.count)
        activatePane(paneID)
        return true
    }
}

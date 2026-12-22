import AppKit
import DachsniffCore

// MARK: - 탭에 파일 놓기
//
// 파일을 탭 위에 놓으면 그 탭의 폴더로 옮기거나 복사한다(Finder 규칙, `FileDropPlanner`).
// 끄는 동안 그 탭을 강조하고, 선택되지 않은 탭 위에 잠시 머물면 그 탭을 연다(스프링 로딩):
// 그대로 목록 안의 하위 폴더까지 끌고 갈 수 있다.

extension TabBarView {
    private static let springLoadDelay: TimeInterval = 0.7

    func updateFileDrop(_ info: NSDraggingInfo) -> NSDragOperation {
        guard let target = tabItem(at: info), let folder = target.url,
              let intent = FileDragSupport.decision(info, into: folder).intent else {
            setFileDropTab(nil)
            return []
        }
        setFileDropTab(target)
        return FileDragSupport.operation(for: intent, mask: info.draggingSourceOperationMask)
    }

    func performFileDrop(_ info: NSDraggingInfo) -> Bool {
        defer { endFileDrop() }
        guard let target = tabItem(at: info), let folder = target.url,
              let intent = FileDragSupport.decision(info, into: folder, isDropping: true).intent else { return false }
        onDropFiles?(FileDragSupport.fileURLs(info), target.tabID, intent)
        return true
    }

    func endFileDrop() {
        setFileDropTab(nil)
    }

    // MARK: - 도움 함수

    private func tabItem(at info: NSDraggingInfo) -> TabItemView? {
        let point = convert(info.draggingLocation, from: nil)
        return itemViews.first { $0.frame.contains(point) }
    }

    private func setFileDropTab(_ tab: TabItemView?) {
        guard tab !== fileDropTab else { return }
        fileDropTab?.isDropTarget = false
        springLoadTimer?.invalidate()
        springLoadTimer = nil
        fileDropTab = tab
        guard let tab else { return }
        tab.isDropTarget = true
        guard !tab.isSelectedTab else { return }
        let tabID = tab.tabID
        let timer = Timer(timeInterval: Self.springLoadDelay, repeats: false) { [weak self] _ in
            guard let self, self.fileDropTab?.tabID == tabID else { return }
            self.onSelectTab?(tabID)
        }
        RunLoop.main.add(timer, forMode: .common)
        springLoadTimer = timer
    }
}

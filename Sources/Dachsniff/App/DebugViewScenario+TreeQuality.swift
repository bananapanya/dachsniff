import AppKit
import DachsniffCore

extension DebugViewScenario {
    func treeQualitySteps() -> [Step] {
        let project = "문서/프로젝트 A"
        let design = project + "/디자인"
        return [
            ("목록 크기 단추로 요청·취소", { next in
                self.check(self.clickSize("문서"), "상위 폴더 계산 시작")
                self.check(self.clickSize("문서"), "같은 단추로 취소")
                let list = self.browser.activeView as? FileListViewController
                self.check(list?.sizeRequest == nil && self.treeItem("문서")?.size == nil, "계산 취소")
                self.check(self.clickSize("사진"), "상위 폴더 다시 계산")
                self.wait("사진 용량", until: { self.treeItem("사진")?.size != nil }) {
                    self.check((self.treeItem("사진")?.size ?? 0) > 0, "상위 폴더 용량")
                    next()
                }
            }),
            ("색인 없이 하위 폴더만 계산", { next in
                self.check(self.clickSize(project), "하위 폴더 계산 시작")
                self.wait("선택한 폴더 크기", until: { self.treeItem(project)?.size != nil }) {
                    self.check((self.treeItem(project)?.size ?? 0) > 0 && self.treeItem("문서")?.size == nil, "한 폴더만 계산")
                    self.check(self.browser.searchIndex?.isStarted == false, "전체 색인 없음")
                    self.capture("manual-size")
                    self.expand(project)
                    self.wait("디자인 표시", until: { self.treeItem(design) != nil }, then: next)
                }
            }),
            ("트리 두 단계와 하위 선택 복귀", { next in
                let url = self.folder(design)
                self.check(self.browser.activeView.select([url]), "하위 선택")
                self.browser.navigate(to: self.folder("사진"))
                self.wait("사진으로 이동", until: { self.browser.activeView.itemCount == 5 }) {
                    self.browser.goBack(nil)
                    self.wait("트리 복원", until: {
                        self.browser.pendingPosition == nil && self.treeItem(design) != nil
                    }) {
                        let list = self.browser.activeView as? FileListViewController
                        self.check(list?.rows.depth(of: url) == 2, "트리 깊이 복원")
                        self.check(list?.selectedItems.first?.name == "디자인", "트리 하위 선택 복원")
                        self.check(self.treeItem(project)?.size == nil, "재방문 시 일회성 집계 제거")
                        self.capture("tree-return")
                        if let item = self.treeItem(project) { list?.toggleTree(item) }
                        self.check(self.treeItem(design) == nil, "하위 접기")
                        next()
                    }
                }
            }),
        ]
    }

    private func clickSize(_ path: String) -> Bool {
        guard let list = browser.activeView as? FileListViewController, let row = list.row(of: folder(path)) else { return false }
        let table = list.tableView
        let col = table.column(withIdentifier: .init(ListColumn.size.rawValue))
        guard col >= 0, let button = table.view(atColumn: col, row: row, makeIfNecessary: true) as? NSButton else { return false }
        return button.sendAction(button.action, to: button.target)
    }

    func checkHiddenTab(_ next: @escaping () -> Void) {
        let original = browser
        let pane = controller.layout.activePane
        let path = "문서/프로젝트 A/디자인"
        let old = treeItem(path)?.size ?? 0
        controller.newTab(inPane: pane.id)
        let other = controller.layout.activeTab.id
        guard browser !== original else {
            check(false, "탭 전환")
            return next()
        }
        let file = folder(path).appendingPathComponent("탭갱신.txt")
        do { try Data(repeating: 1, count: 65_536).write(to: file) } catch { check(false, "파일 추가") }
        wait("보류", timeout: 15, until: { original.deferredFolderSizes }) {
            self.check(original.deferredFolderSizes, "가려진 탭 갱신 보류")
            self.controller.selectTab(pane.selectedTab.id)
            self.wait("갱신", until: { (self.treeItem(path)?.size ?? 0) > old }) {
                self.check(self.hasIndexedSize(path) && !original.deferredFolderSizes, "탭 복귀 후 최신 크기")
                self.controller.closeTab(other)
                next()
            }
        }
    }
}

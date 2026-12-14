import AppKit
import DachsniffCore

extension DebugViewScenario {
    /// 실제 디스크 대신 이 프로세스의 임시 트리만 색인한다.
    func leanSteps() -> [Step] {
        var steps: [Step] = [
            ("일반 탐색 및 Spotlight 검색 중 색인 대기", { next in
                let browser = self.browser
                browser.findInPane(nil)
                let bar = browser.search.bar
                bar.criteria = .init(text: "사진", scope: .currentFolder, includesContent: false)
                bar.onChange?(bar.criteria)
                self.after(0.25) {
                    self.check(browser.searchIndex?.isStarted == false && browser.isShowingSearchResults, "일반 검색")
                    browser.closeSearch()
                    browser.navigate(to: self.folder("사진"))
                    next()
                }
            })
        ]
        for mode in [ViewMode.list, .icon, .gallery, .column] {
            steps.append(("\(mode.title) 선택 반전", { next in
                self.switchMode(mode)
                let browser = self.browser
                self.wait("보기 준비", until: { browser.activeView.itemCount == 5 }) {
                    self.check(browser.content.mode == mode, "보기 전환")
                    browser.focus()
                    self.select(["산.png", "목록.txt"])
                    browser.invertSelection(nil)
                    self.check(Set(browser.activeView.selectedItems.map(\.name)) == ["도시.png", "바다.png", "설명.md"], "일부 반전")
                    browser.invertSelection(nil)
                    self.check(Set(browser.activeView.selectedItems.map(\.name)) == ["산.png", "목록.txt"], "두 번 반전")
                    browser.activeView.clearSelection()
                    browser.invertSelection(nil)
                    self.check(browser.activeView.selectedItems.count == 5, "전체 선택")
                    browser.invertSelection(nil)
                    self.check(browser.activeView.selectedItems.isEmpty, "전체 해제")
                    next()
                }
            }))
        }
        steps.append(("그룹 머리글과 필터에 가려진 항목 제외", { next in
            self.switchMode(.list)
            let browser = self.browser
            browser.changeViewSettings { $0.grouping = .kind }
            self.wait("목록", until: { browser.activeView.itemCount == 5 }) {
                browser.filterCurrentFolder(nil)
                MainActor.assumeIsolated { browser.folderFilter?.update(text: "png") }
                self.wait("필터", until: { browser.activeView.itemCount == 3 }) {
                    self.check(!browser.canInvertSelection, "입력 중 반전 안 함")
                    self.check(browser.content.mode == .list, "보기 전환")
                    browser.focus()
                    self.select(["산.png"])
                    browser.invertSelection(nil)
                    let list = browser.activeView as? FileListViewController
                    self.check(list?.tableView.numberOfSelectedRows == 2 &&
                        Set(browser.activeView.selectedItems.map(\.name)) == ["바다.png", "도시.png"], "필터 안에서만 반전")
                    browser.closeFolderFilter()
                    browser.changeViewSettings { $0.grouping = .none }
                    self.check(browser.searchIndex?.isStarted == false, "필터 후에도 색인 대기")
                    next()
                }
            }
        }))
        steps.append(("위치 기억용 임시 파일 준비", { next in
            let directory = self.folder("위치")
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for number in 0..<150 {
                    try Data().write(to: directory.appendingPathComponent("항목\(number).txt"))
                }
            } catch {
                self.check(false, "임시 폴더 준비")
            }
            self.browser.navigate(to: directory)
            next()
        }))
        for mode in [ViewMode.list, .icon, .gallery, .column] {
            steps.append(("\(mode.title) 앞뒤 이동", { next in
                self.switchMode(mode)
                self.wait("위치 폴더", until: { self.browser.activeView.itemCount == 150 }) {
                    self.after(0.2) { self.testPosition(mode, next) }
                }
            }))
        }
        steps.append(("색인 전 트리 펼치기", { next in
            self.switchMode(.list)
            self.browser.navigate(to: Self.root)
            self.wait("문서 폴더", until: { self.treeItem("문서") != nil }) {
                self.expand("문서")
                self.wait("프로젝트 폴더", until: { self.treeItem("문서/프로젝트 A") != nil }) {
                    self.check(self.treeItem("문서/프로젝트 A")?.size == nil, "색인 전에는 미집계")
                    next()
                }
            }
        }))
        steps.append(contentsOf: self.treeQualitySteps())
        steps.append(("퀵서치 전 수동 재색인 확인", { next in
            guard let service = self.browser.searchIndex else { return next() }
            self.check(!service.isStarted && service.status.state == .idle, "탐색하는 동안 색인 없음")
            service.rebuild()
            self.wait("수동 색인", until: { service.status.state == .ready }) {
                self.check(service.status.entryCount >= 150, "수동 재색인")
                next()
            }
        }))
        steps.append(("색인 전후에 펼친 트리의 용량과 검색", { next in
            let project = "문서/프로젝트 A"
            let design = project + "/디자인"
            self.wait("이미 펼친 트리 용량", until: { self.hasIndexedSize(project) }) {
                self.check(self.hasIndexedSize(project), "색인 준비 후 용량 표시")
                self.expand(project)
                self.wait("새로 펼친 트리 용량", until: { self.hasIndexedSize(design) }) {
                    self.check(self.hasIndexedSize(design), "여러 단계 아래 용량 표시")
                    self.capture("tree-size")
                    self.testTreeChange(in: design, next)
                }
            }
        }))
        steps.append(("비활성 탭은 돌아올 때만 크기 갱신", { next in self.checkHiddenTab(next) }))
        return steps
    }

    func treeItem(_ path: String) -> FileItem? {
        guard let list = browser.activeView as? FileListViewController,
              let row = list.row(of: folder(path)) else { return nil }
        return list.item(at: row)
    }

    func expand(_ path: String) {
        guard let list = browser.activeView as? FileListViewController else { return check(false, "목록 보기") }
        check(list.select([folder(path)]) && list.handleTreeKey(right: true), "\(path) 펼치기")
    }

    func hasIndexedSize(_ path: String) -> Bool {
        guard let size = treeItem(path)?.size, size > 0 else { return false }
        return size == browser.searchIndex?.folderSizes.table?.size(ofFolderAt: SearchIndexService.canonicalPath(folder(path)))
    }

    private func testTreeChange(in path: String, _ next: @escaping () -> Void) {
        guard let old = treeItem(path)?.size, let service = browser.searchIndex else {
            check(false, "크기 비교 준비")
            return next()
        }
        let file = folder(path).appendingPathComponent("용량확인.txt")
        do {
            try Data(repeating: 1, count: 131_072).write(to: file)
        } catch {
            check(false, "용량 확인 파일 생성")
            return next()
        }
        wait("하위 파일 변경 반영", timeout: 14, until: { (self.treeItem(path)?.size ?? 0) > old }) {
            self.check((self.treeItem(path)?.size ?? 0) > old && self.hasIndexedSize(path), "트리 용량 실시간 갱신")
            service.search(SearchQuery(text: "용량확인")) { page in
                self.check(page.hits.contains { Self.relative($0.url) == Self.relative(file) }, "새 파일 퀵서치")
                next()
            }
        }
    }

    private func testPosition(_ mode: ViewMode, _ next: @escaping () -> Void) {
        let browser = browser
        let names = ["항목64.txt", "항목65.txt"]
        select(names)
        guard let scroll = browser.activeView.positionScrollView else {
            check(false, "스크롤 뷰")
            return next()
        }
        scroll.layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin = mode == .gallery ? NSPoint(x: 520, y: 0) : NSPoint(x: 0, y: 520)
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
        let saved = clip.bounds.origin
        check(browser.content.mode == mode, "위치 기록 보기")
        check(saved.x > 0 || saved.y > 0, "스크롤 가능")
        browser.navigate(to: folder("사진"))
        wait("사진", until: { browser.activeView.itemCount == 5 }) {
            self.select(["설명.md"])
            browser.goBack(nil)
            self.wait("뒤로", until: { browser.activeView.itemCount == 150 && browser.pendingPosition == nil }) {
                self.after(0.2) {
                    self.check(browser.content.mode == mode, "돌아온 보기")
                    let restored = browser.activeView.positionScrollView?.contentView.bounds.origin ?? .zero
                    self.check(abs(restored.x - saved.x) < 2 && abs(restored.y - saved.y) < 2, "스크롤 \(saved) → \(restored)")
                    self.check(Set(browser.activeView.selectedItems.map(\.name)) == Set(names), "뒤로 다중 선택")
                    browser.goForward(nil)
                    self.wait("앞으로", until: { browser.activeView.itemCount == 5 && browser.pendingPosition == nil }) {
                        self.check(browser.activeView.selectedItems.map(\.name) == ["설명.md"], "앞으로 선택 복원")
                        browser.goBack(nil)
                        self.wait("복귀", until: { browser.activeView.itemCount == 150 && browser.pendingPosition == nil }, then: next)
                    }
                }
            }
        }
    }
}

import AppKit
import DachsniffCore

extension DebugViewScenario {
    /// 현재 프로세스의 임시 트리와 설정만 사용한다. 실제 서버·휴지통은 열지 않는다.
    func browserSteps() -> [Step] {
        [
            ("목록에서 사진 폴더 펼치기", { next in
                self.switchMode(.list)
                self.select(["사진"])
                guard let list = self.browser.activeView as? FileListViewController,
                      list.handleTreeKey(right: true) else { return self.failed("펼치기", next) }
                let url = Self.root.appendingPathComponent("사진/설명.md")
                self.wait("하위 항목", until: { list.row(of: url) != nil }) {
                    guard list.rows.depth(of: url) == 1 else { return self.failed("하위 항목 깊이", next) }
                    self.capture("tree")
                    list.select([url])
                    guard list.handleTreeKey(right: false), list.handleTreeKey(right: false),
                          list.row(of: url) == nil else { return self.failed("부모 선택과 접기", next) }
                    next()
                }
            }),
            ("여러 폴더 열기와 닫은 탭 복원", { next in
                self.select(["사진", "문서"])
                self.browser.openSelection(nil)
                guard self.controller.layout.activePane.tabs.count == 3 else { return self.failed("새 탭", next) }
                let url = self.controller.layout.activeTab.url
                self.controller.closeBrowserTab(nil)
                self.controller.reopenClosedTab(nil)
                guard self.controller.layout.activeTab.url == url else { return self.failed("닫은 탭 복원", next) }
                self.capture("tabs")
                next()
            }),
            ("최근 사용 항목", { next in
                self.browser.showRecents(nil)
                self.after(0.5) {
                    guard let window = self.controller.window, let sheet = window.attachedSheet else {
                        return self.failed("최근 사용 항목", next)
                    }
                    DebugSnapshot.capture(sheet, name: "recents")
                    window.endSheet(sheet)
                    next()
                }
            }),
            ("일괄 이름 변경 미리보기", { next in
                self.browser.navigate(to: self.folder("사진"))
                self.after(0.5) {
                    self.select(["바다.png", "산.png"])
                    self.browser.renameSelectedItem(nil)
                    self.after(0.5) {
                        guard let window = self.controller.window, let sheet = window.attachedSheet else {
                            return self.failed("일괄 이름 변경", next)
                        }
                        DebugSnapshot.capture(sheet, name: "rename")
                        window.endSheet(sheet, returnCode: .alertSecondButtonReturn)
                        next()
                    }
                }
            }),
            ("패키지 내용과 심볼릭 링크 원본 보기", { next in
                let package = self.folder("테스트.app")
                let link = Self.root.appendingPathComponent("설명 링크")
                do {
                    try FileManager.default.createDirectory(at: package.appendingPathComponent("Contents"),
                                                            withIntermediateDirectories: true)
                    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "사진/설명.md")
                } catch { return self.failed(error.localizedDescription, next) }
                self.browser.navigate(to: Self.root)
                self.wait("패키지", until: { self.browser.activeView.items.contains { $0.name == "테스트.app" } }) {
                    self.select(["테스트.app"])
                    self.browser.showPackageContents(nil)
                    self.wait("패키지 내부", until: { self.browser.activeView.items.contains { $0.name == "Contents" } }) {
                        guard self.browser.currentURL.path == package.path else { return self.failed("패키지 내용", next) }
                        self.browser.navigate(to: Self.root)
                        self.wait("링크", until: { self.browser.activeView.items.contains { $0.isLink } }) {
                            self.select(["설명 링크"])
                            self.browser.revealOriginal(nil)
                            self.wait("링크 원본", until: { self.browser.activeView.selectedItems.first?.name == "설명.md" }) {
                                guard self.browser.activeView.selectedItems.first?.name == "설명.md" else {
                                    return self.failed("링크 원본", next)
                                }
                                self.capture("original")
                                next()
                            }
                        }
                    }
                }
            }),
            ("검색 조건 저장과 재사용", { next in
                let request = PaneSearchRequest(text: "설명", scope: .folder(self.folder("사진")), includesContent: false)
                guard let saved = SmartFolder(name: "사진 설명", request: request) else { return self.failed("검색 저장", next) }
                BrowserLibrary.shared.save(saved)
                self.browser.navigate(to: Self.root)
                self.browser.openShortcut(.smart(saved))
                self.wait("저장된 검색의 결과", until: {
                    self.browser.isShowingSearchResults && self.browser.activeView.items.contains { $0.name == "설명.md" }
                }) {
                    guard self.browser.isShowingSearchResults, self.browser.currentURL.path == self.folder("사진").path,
                          self.browser.activeView.items.contains(where: { $0.name == "설명.md" }) else {
                        return self.failed("스마트 폴더", next)
                    }
                    self.capture("smart")
                    self.browser.closeSearch()
                    next()
                }
            })
        ]
    }

    private func failed(_ title: String, _ next: () -> Void) {
        DebugSnapshot.log("확인 실패 · \(title)")
        next()
    }
}

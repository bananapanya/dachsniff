import AppKit
import FinderPlusCore

// MARK: - `views` 시나리오의 나머지 단계: 컬럼 보기의 검색, 숨김 파일, 경로 자동완성

extension DebugViewScenario {
    func viewStepsContinued() -> [Step] {
        [
            ("컬럼 보기에서 ⌘F → \"바다\": 결과 동안 목록, 기억한 보기 방식은 컬럼", { next in
                self.browser.findInPane(nil)
                let bar = self.browser.search.bar
                bar.criteria = SearchBarView.Criteria(text: "바다", scope: .currentFolder, includesContent: false)
                bar.onChange?(bar.criteria)
                // Spotlight는 임시 폴더를 색인하지 않을 수 있어 결과 내용은 확인하지 않는다.
                DebugSnapshot.log("  결과 모드: \(self.browser.isShowingSearchResults), 화면 \(self.browser.content.mode.title), 설정 \(self.browser.viewSettings.mode.title), 위치 도움말 \(self.browser.activeView.showsItemLocations)")
                DebugSnapshot.log("  빈 곳에 놓을 폴더: \(self.browser.interactions.folderURL.map(Self.relative) ?? "없음"), 지켜보는 폴더 \(self.browser.watcher.watchedPaths.count)개")
                self.after(0.5) {
                    _ = self.browser.cancelFromContent()
                    self.after(0.8) {
                        DebugSnapshot.log("  검색을 닫은 뒤: 결과 모드 \(self.browser.isShowingSearchResults), 화면 \(self.browser.content.mode.title)")
                        self.logView()
                        next()
                    }
                }
            }),
            ("아이콘 보기에서 숨김 파일 보기(⇧⌘.) → 숨김 폴더·파일이 흐리게 보임 → 다시 끔", { next in
                self.browser.navigate(to: self.folder(""))
                self.switchMode(.icon)
                self.browser.toggleHiddenFiles(nil)
                self.after(0.6) {
                    self.logView()
                    self.capture("icon-hidden")
                    self.browser.toggleHiddenFiles(nil)
                    self.after(0.5) { self.logView(); next() }
                }
            }),
            ("경로 자동완성: 입력 \"…/문서/프\" → Tab → Return", { next in
                let pathBar = self.browser.pathBar
                pathBar.beginEditing()
                let field = pathBar.inputField
                let typed = Self.root.appendingPathComponent("문서").path + "/프"
                (field.currentEditor() as? NSTextView)?.string = typed
                pathBar.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
                self.wait("자동완성 후보", until: { pathBar.completionController.popup.isVisible }) {
                    let candidates = pathBar.completionController.state.candidates.map(\.name)
                    DebugSnapshot.log("  후보: \(candidates), 목록 보임: \(pathBar.completionController.popup.isVisible)")
                    DebugSnapshot.capture(pathBar.completionController.popup.window, name: "completion")
                    let editor = field.currentEditor() as? NSTextView ?? NSTextView()
                    _ = pathBar.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:)))
                    DebugSnapshot.log("  Tab 뒤: \(Self.relative(URL(fileURLWithPath: editor.string)))")
                    _ = pathBar.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:)))
                    self.after(0.6) {
                        DebugSnapshot.log("  Return 뒤 현재 폴더: \(Self.relative(self.browser.currentURL)), 목록 보임: \(pathBar.completionController.popup.isVisible)")
                        self.logView()
                        next()
                    }
                }
            }),
        ]
    }
}

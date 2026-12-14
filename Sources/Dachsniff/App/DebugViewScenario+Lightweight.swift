import AppKit
import DachsniffCore

extension DebugViewScenario {
    /// 임시 트리만 사용한다. 이 시나리오에서는 검색 색인도 시작하지 않는다.
    func lightweightSteps() -> [Step] {
        var steps: [Step] = [
            ("사진 폴더 열기", { next in
                self.browser.navigate(to: self.folder("사진"))
                next()
            })
        ]
        for mode in [ViewMode.list, .icon, .gallery, .column] {
            steps.append(("\(mode.title)에서 초성 필터와 선택 복원", { next in
                self.switchMode(mode)
                self.wait("사진 열기", until: { self.browser.activeView.items.count == 5 }) {
                    self.checkFilter(mode, next)
                }
            }))
        }
        steps.append(("키보드 필터와 새 항목 반영", { next in
            self.switchMode(.list)
            self.wait("목록", until: { self.browser.activeView.itemCount == 5 }) {
                self.checkKeyboardFilter(next)
            }
        }))
        steps.append(("방문 기록에서 여러 단계 이동", { next in
            self.switchMode(.list)
            self.browser.navigate(to: self.folder("문서"))
            self.browser.historyMenu(.back)?.performActionForItem(at: 1)
            self.check(Self.relative(self.browser.currentURL) == "(트리)", "뒤로 두 단계")
            self.browser.historyMenu(.forward)?.performActionForItem(at: 0)
            self.check(Self.relative(self.browser.currentURL) == "사진", "앞으로 한 단계")
            next()
        }))
        steps.append(("분할 칸 전송 준비", { next in
            self.controller.splitPaneRight(nil)
            self.browser.navigate(to: self.folder("문서"))
            self.controller.focusPreviousPane(nil)
            next()
        }))
        steps.append(("다른 칸에 복사", { next in
            self.select(["설명.md"])
            self.press(8, "c", [.control, .command])
            self.waitForOperations {
                self.check(self.existsInFixture("문서/설명.md") && self.existsInFixture("사진/설명.md"), "복사")
                self.capture("copy")
                next()
            }
        }))
        steps.append(("다른 칸으로 이동한 뒤 실행 취소", { next in
            self.select(["목록.txt"])
            self.press(46, "m", [.control, .command])
            self.waitForOperations {
                self.check(self.existsInFixture("문서/목록.txt") && !self.existsInFixture("사진/목록.txt"), "이동")
                self.browser.undo(nil)
                self.waitForOperations {
                    self.check(!self.existsInFixture("문서/목록.txt") && self.existsInFixture("사진/목록.txt"), "이동 복원")
                    next()
                }
            }
        }))
        return steps
    }

    private func checkFilter(_ mode: ViewMode, _ next: @escaping () -> Void) {
        let browser = browser
        let generation = browser.loadGeneration
        select(["산.png"])
        browser.focus()
        browser.filterCurrentFolder(nil)
        MainActor.assumeIsolated {
            browser.folderFilter?.update(text: "산")
            browser.folderFilter?.update(text: "ㅂㄷ png")
        }
        wait("초성 필터", until: { browser.activeView.items.map(\.name) == ["바다.png"] }) {
            self.check(browser.activeView.items.map(\.name) == ["바다.png"], "\(mode.title) 필터")
            self.check(browser.activeView.itemCount == 1, "필터 결과 개수")
            if mode == .list { self.capture("filter") }
            browser.goBack(nil)
            self.check(browser.folderFilter == nil && browser.activeView.items.count == 5, "전체 표시")
            self.check(browser.activeView.selectedItems.map(\.name) == ["산.png"], "선택 복원")
            self.check(browser.loadGeneration == generation, "폴더 재조회 없음")
            next()
        }
    }

    private func press(_ code: UInt16, _ text: String, _ modifiers: NSEvent.ModifierFlags = []) {
        guard let window = controller.window,
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil,
                                           characters: text, charactersIgnoringModifiers: text,
                                           isARepeat: false, keyCode: code) else { return }
        if modifiers.isEmpty {
            window.sendEvent(event)
        } else {
            // 스냅샷은 창을 활성화하지 않으므로 응답자 탐색에 쓸 키 윈도우가 없다.
            let action = text == "c" ? #selector(BrowserWindowController.copyToOtherPane(_:))
                                      : #selector(BrowserWindowController.moveToOtherPane(_:))
            let menus = NSApp.mainMenu?.items.compactMap(\.submenu) ?? []
            guard let item = menus.flatMap(\.items).first(where: { $0.action == action }) else {
                return check(false, "전송 메뉴")
            }
            let previous = item.target
            if NSApp.keyWindow == nil { item.target = controller }
            defer { item.target = previous }
            check(controller.validateMenuItem(item), "전송 가능 " + text)
            check(NSApp.mainMenu?.performKeyEquivalent(with: event) == true, "전송 단축키 " + text)
        }
    }

    private func checkKeyboardFilter(_ next: @escaping () -> Void) {
        let browser = browser
        browser.focus()
        press(44, "/")
        guard browser.folderFilter != nil, let editor = controller.window?.firstResponder as? NSTextView else {
            check(false, "필터 단축키와 입력 포커스")
            next()
            return
        }
        editor.insertText("txt", replacementRange: editor.selectedRange())
        press(36, "\r")
        wait("Return으로 결과 선택", until: { browser.activeView.selectedItems.map(\.name) == ["목록.txt"] }) {
            let selected = browser.activeView.selectedItems.map(\.name)
            self.check(browser.activeView.itemCount == 1 && browser.isFocusInContent && selected == ["목록.txt"], "입력 직후 Return")
            let url = self.folder("사진").appendingPathComponent("추가.txt")
            try? "추가".write(to: url, atomically: true, encoding: .utf8)
            self.wait("필터 중 파일 추가", until: { browser.activeView.itemCount == 2 }) {
                self.check(Set(browser.activeView.items.map(\.name)) == ["목록.txt", "추가.txt"], "변경 반영")
                self.press(53, "\u{1b}")
                self.check(browser.folderFilter == nil && browser.activeView.itemCount == 6, "목록 Esc")
                self.press(44, "/")
                self.press(53, "\u{1b}")
                self.check(browser.folderFilter == nil && browser.isFocusInContent, "입력 중 Esc")
                try? FileManager.default.removeItem(at: url)
                next()
            }
        }
    }

    private func existsInFixture(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: Self.root.appendingPathComponent(path).path)
    }

    private func check(_ ok: Bool, _ title: String) {
        DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · \(title)")
    }
}

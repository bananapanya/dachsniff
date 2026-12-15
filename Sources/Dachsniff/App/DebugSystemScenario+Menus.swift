import AppKit
import DachsniffCore

// MARK: - system-menus: 문맥·파일·이동 메뉴, 장식, 정보 창, 사이드바 태그, 서비스, 꺼내기

extension DebugSystemScenario {
    func menuSteps() -> [Step] {
        [
            ("목록: 태그 점과 iCloud 배지", { done in
                self.switchMode(.list)
                self.logDecorations("목록", expecting: "보고서.txt") {
                    self.capture("list")
                    done()
                }
            }),
            ("문맥 메뉴: 파일 하나", { done in
                self.select(["보고서.txt"])
                self.logContextMenu("파일", then: done)
            }),
            ("문맥 메뉴: 폴더 하나", { done in
                self.select(["폴더"])
                self.logContextMenu("폴더", then: done)
            }),
            ("문맥 메뉴: 여러 항목(iCloud 자리 표시자와 내려받은 항목 포함)", { done in
                self.select(["보고서.txt", "메모.md", "클라우드.pdf", "받은 파일.txt"])
                self.logContextMenu("여러 항목", then: done)
            }),
            ("장식 캐시가 비었을 때의 문맥 메뉴", { done in self.checkColdMenu(done) }),
            ("폴더 전환 중 같은 항목을 다시 요청", { done in self.checkDecorationReset(done) }),
            ("응답이 늦은 아이콘 조회", { done in self.checkSlowIcon(done) }),
            ("이전 볼륨 응답이 늦게 오는 동안 연속 탐색", { done in self.checkSlowVolume(done) }),
            ("문맥 메뉴: 빈 곳", { done in
                self.select([])
                self.logContextMenu("빈 곳", then: done)
            }),
            ("문맥 메뉴: 볼륨(가짜 USB) · 사이드바의 볼륨 행", { done in
                self.browser.volumeProvider = { [Self.fakeVolume] }
                self.select(["USB"])
                self.logContextMenu("볼륨", then: {
                    let items = self.controller.sidebar.contextMenuItems(for: SidebarItem(volume: Self.fakeVolume, info: nil))
                    let menu = NSMenu()
                    items.forEach(menu.addItem)
                    DebugSnapshot.log("  사이드바 볼륨 행 메뉴: \(Self.describe(menu))")
                    done()
                })
            }),
            ("파일 메뉴: 파일 하나 / 볼륨 / 없음", { done in
                self.select(["메모.md"])
                self.logMainMenu("파일")
                self.select(["USB"])
                self.logMainMenu("파일")
                self.select([])
                self.logMainMenu("파일")
                self.checkFileMenu()
                done()
            }),
            ("태그를 읽는 중 색 점을 누르면 붙어 있던 태그 제거", { done in
                let url = self.url("보관.zip")
                let row = TagColorRowView(urls: [url], center: .shared)
                row.loadSelection()
                row.toggle(StandardTags.tag(for: .red)!)
                self.wait("기존 태그 제거", until: { TagService().tags(of: url).isEmpty }) {
                    DebugSnapshot.log("  태그를 읽기 전 클릭 처리: \(TagService().tags(of: url).isEmpty)")
                    done()
                }
            }),
            ("앱·이동·검색·도움말 메뉴(단축키)", { done in
                self.logMainMenu("Dachsniff")
                self.logMainMenu("이동")
                self.logMainMenu("검색")
                self.logMainMenu("도움말")
                let help = NSApp.mainMenu?.items.last?.submenu
                DebugSnapshot.log("  도움말 메뉴가 마지막이고 시스템 도움말 메뉴로 등록: \(help?.title == "도움말" && NSApp.helpMenu === help)")
                self.checkNavigationShortcuts()
                done()
            }),
            ("이동 메뉴로 응용 프로그램 → 뒤로", { done in
                self.sendMenu("이동", tag: GoDestination.applications.menuTag)
                DebugSnapshot.log("  현재 폴더: \(Self.relative(self.browser.currentURL))")
                self.browser.goBack(nil)
                self.wait("트리로 돌아옴", until: { self.browser.activeView.itemCount > 0 }) { done() }
            }),
            ("정보 가져오기(⌘I, 메뉴 경로) · 요약 정보(⌃⌘I)", { done in self.infoWindows(done) }),
            ("태그 바꾸기(메뉴와 같은 경로) → 알림으로 장식 갱신", { done in
                TagCenter.shared.apply(adding: [StandardTags.tag(for: .blue)!], removing: [], to: [self.url("일반.txt")])
                self.logDecorations("파란색 더한 뒤", expecting: "일반.txt", then: done)
            }),
            ("다른 앱처럼 xattr로 태그 바꾸기 → 실시간 갱신으로 장식 갱신", { done in
                try? TagService().setTags([StandardTags.tag(for: .gray)!], of: self.url("보고서.txt"))
                self.wait("회색 점", until: { self.decorationSummary(for: self.url("보고서.txt"), in: self.browser.activeView) == "점 gray" }) {
                    DebugSnapshot.log("  장식(xattr 바꾼 뒤): \(self.decorationSummary())")
                    done()
                }
            }),
            ("아이콘 보기: 장식", { done in
                self.switchMode(.icon) {
                    self.logDecorations("아이콘", expecting: "메모.md") {
                        self.capture("icon")
                        done()
                    }
                }
            }),
            ("컬럼 보기: 장식", { done in
                self.switchMode(.column) {
                    self.logDecorations("컬럼", expecting: "메모.md") {
                        self.capture("column")
                        done()
                    }
                }
            }),
            ("갤러리 보기: 장식(큰 미리보기 아래 정보 줄)", { done in
                self.switchMode(.gallery) {
                    self.select(["메모.md"])
                    self.logDecorations("갤러리", expecting: "메모.md") {
                        self.capture("gallery")
                        self.switchMode(.list, then: done)
                    }
                }
            }),
            ("서비스 메뉴·공유 단추(보기 방식마다)", { done in self.services(done) }),
            ("사이드바: 태그 묶음 · 태그 누르기", { done in
                for line in self.controller.sidebar.outlineSummary { DebugSnapshot.log("  사이드바 \(line)") }
                self.controller.sidebar.onSelectTag?(StandardTags.tag(for: .red)!)
                let search = self.browser.search
                DebugSnapshot.log("  태그 검색: 결과 모드 \(self.browser.isShowingSearchResults), 막대 “\(search.bar.filterTag?.name ?? "")”, 질의 \(search.request?.spotlightQuery ?? "없음")")
                self.capture("sidebar-tag")
                self.browser.closeSearch()
                DebugSnapshot.log("  검색 닫음: 결과 모드 \(self.browser.isShowingSearchResults), 막대 태그 \(search.bar.filterTag?.name ?? "없음")")
                done()
            }),
            ("다중 태그 편집과 변경 알림", { done in self.checkBatchTags(done) }),
            ("대용량 폴더와 전송 대기열", { done in
                self.checkScrollMemory()
                self.checkTransfers()
                self.checkThumbnails(done)
            }),
            ("꺼내기(가로챔) → 해제 알림 → 볼륨을 보던 탭은 홈으로", { done in self.eject(done) }),
        ]
    }

    private func checkNavigationShortcuts() {
        guard let main = NSApp.mainMenu, let window = controller.window else { return }
        func press(_ code: UInt16, _ key: String, _ action: Selector) -> Bool {
            guard let item = main.items.compactMap(\.submenu).flatMap(\.items).first(where: {
                $0.action == action && $0.keyEquivalent == key
            }), let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                             timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                             characters: key, charactersIgnoringModifiers: key,
                                             isARepeat: false, keyCode: code) else { return false }
            // 스냅샷에는 키 윈도우가 없으므로 이 항목의 수신자만 지정한다.
            let previous = item.target
            item.target = browser
            defer { item.target = previous }
            return main.performKeyEquivalent(with: event)
        }
        let path = press(37, "l", #selector(BrowserViewController.editPath(_:)))
        DebugSnapshot.log("  ⌘L 경로 입력: \(path && browser.pathBar.inputField.currentEditor() != nil)")
        browser.focus()
        let find = press(3, "f", #selector(BrowserViewController.findInPane(_:)))
        DebugSnapshot.log("  ⌘F 찾기: \(find && browser.isSearchBarVisible)")
        browser.closeSearch()
    }

    private func checkFileMenu() {
        guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "파일" }),
              let delegate = menu.delegate as? FileMenuController else { return }
        MainActor.assumeIsolated {
            for (names, expected) in [(["보관.zip"], "압축 풀기"), (["바로가기"], "원본 보기"),
                                      (["예제.app"], "패키지 내용 보기"), (["보관.zip", "일반.txt"], ""), ([], "")] {
                select(names)
                delegate.menuNeedsUpdate(menu)
                let shown = [delegate.packageItem, delegate.originalItem, delegate.extractItem]
                    .filter { !$0.isHidden }.map(\.title).joined()
                let usable = [delegate.shareItem, delegate.openWithItem].allSatisfy {
                    $0.isEnabled == !names.isEmpty && ($0.submenu != nil) == !names.isEmpty
                }
                let ok = shown == expected && usable && browser.activeView.actionItemCount == names.count
                DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · 파일 메뉴 \(names) → \(shown)")
            }
        }
    }

    /// 메인 메뉴의 항목을 앱이 보내듯 보낸다(대상 없이 응답자에게).
    func sendMenu(_ title: String, tag: Int) {
        guard let menu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == title }),
              let item = menu.items.first(where: { $0.tag == tag && $0.action != nil }), let action = item.action else { return }
        _ = browser.perform(action, with: item)
    }

    private func infoWindows(_ done: @escaping () -> Void) {
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        func newWindows() -> [NSWindow] { NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) && $0.isVisible } }
        select(["보고서.txt"])
        guard let fileMenu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "파일" }),
              let info = fileMenu.items.first(where: { $0.action == #selector(BrowserViewController.getInfo(_:)) }),
              let summary = fileMenu.items.first(where: { $0.action == #selector(BrowserViewController.getSummaryInfo(_:)) }) else {
            DebugSnapshot.log("  파일 메뉴에 정보 가져오기가 없음")
            return done()
        }
        _ = browser.perform(info.action, with: info)
        after(1.0) {
            let opened = newWindows()
            DebugSnapshot.log("  ⌘I 뒤 새 창: \(opened.map(\.title))")
            if let window = opened.first { self.capture("info", window: window) }
            self.select(["메모.md", "일반.txt", "폴더"])
            let shown = Set(opened.map(ObjectIdentifier.init))
            _ = self.browser.perform(summary.action, with: summary)
            self.after(1.0) {
                let summaries = newWindows().filter { !shown.contains(ObjectIdentifier($0)) }
                DebugSnapshot.log("  ⌃⌘I 뒤 새 창: \(summaries.map(\.title))")
                if let window = summaries.first { self.capture("info-summary", window: window) }
                InfoWindowPresenter.shared.closeAll()
                done()
            }
        }
    }

    private func services(_ done: @escaping () -> Void, modes: [ViewMode] = [.list, .icon, .column, .gallery], lines: [String] = []) {
        guard let mode = modes.first else { return finishServices(done, lines: lines) }
        switchMode(mode) {
            var lines = lines
            lines.append(self.serviceLine(mode))
            self.services(done, modes: Array(modes.dropFirst()), lines: lines)
        }
    }

    private func serviceLine(_ mode: ViewMode) -> String {
        do {
            let view = browser.activeView
            for names in [["메모.md", "보고서.txt"], ["메모.md"], []] {
                if names.isEmpty { view.clearSelection() } else { view.select(names.map(url)) }
                if view.actionItemCount != view.actionItems.count || view.actionItemCount != names.count {
                    DebugSnapshot.log("  확인 실패 · \(mode.title) 메뉴 대상 \(view.actionItemCount)개, 예상 \(names.count)개")
                }
            }
            browser.activeView.select([url("보고서.txt")])
            let requestor = browser.validRequestor(forSendType: .fileURL, returnType: nil)
            var written = "-"
            if let provider = requestor as? FileServicesProvider {
                written = MainActor.assumeIsolated {
                    let pasteboard = NSPasteboard(name: NSPasteboard.Name("local.dachsniff.snapshot.services.\(ProcessInfo.processInfo.processIdentifier)"))
                    defer { pasteboard.releaseGlobally() }
                    let ok = provider.writeSelection(to: pasteboard, types: [.fileURL, SystemServices.filenamesType])
                    let paths = (pasteboard.propertyList(forType: SystemServices.filenamesType) as? [String])?
                        .map { URL(fileURLWithPath: $0).lastPathComponent } ?? []
                    return ok ? paths.joined(separator: ",") : "실패"
                }
            }
            return "\(mode.title): 제공자 \(requestor is FileServicesProvider ? "있음" : "없음"), 써 준 것 [\(written)], 공유 단추 \(browser.toolbar.shareButton.isEnabled ? "켜짐" : "꺼짐")"
        }
    }

    private func finishServices(_ done: @escaping () -> Void, lines: [String]) {
        var lines = lines
        switchMode(.list) {
            self.select([])
            let none = self.browser.validRequestor(forSendType: .fileURL, returnType: nil)
            lines.append("선택 없음: 제공자 \(none is FileServicesProvider ? "있음" : "없음"), 공유 단추 \(self.browser.toolbar.shareButton.isEnabled ? "켜짐" : "꺼짐")")
            let services = NSApp.servicesMenu.map { "앱 메뉴의 서비스 메뉴 \($0 === NSApp.mainMenu?.items.first?.submenu?.items.first { $0.title == "서비스" }?.submenu ? "연결됨" : "다름")" } ?? "서비스 메뉴 없음"
            lines.append(services)
            lines.forEach { DebugSnapshot.log("  \($0)") }
            done()
        }
    }

    private func eject(_ done: @escaping () -> Void) {
        let volume = Self.fakeVolume
        controller.openInNewTab(volume.url.appendingPathComponent("사진", isDirectory: true))
        logTabs("꺼내기 전")
        browser.volumeProvider = { [volume] }
        let item = NSMenuItem(title: "", action: #selector(BrowserViewController.ejectVolumes(_:)), keyEquivalent: "e")
        DebugSnapshot.log("  ⌘E 검사: \(browser.validateMenuItem(item) ? "켜짐" : "꺼짐"), 제목 “\(item.title)”")
        browser.ejectVolumes(item)
        // 실제 해제 대신 해제 알림을 받은 것처럼 한다.
        Self.router?.coordinator?.volumeDidUnmount(volume.url)
        wait("홈으로", until: { !(self.controller.activeBrowser?.currentURL.path.contains("/USB") ?? true) }) {
            self.logTabs("해제 뒤")
            done()
        }
    }
}

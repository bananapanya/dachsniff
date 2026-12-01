import AppKit
import DachsniffCore

// MARK: - system-app: 설정 창(실제 연결, 읽기만), 열기 요청, 마지막 창 닫은 뒤 다시 열기

extension DebugSystemScenario {
    func appSteps() -> [Step] {
        [
            ("설정 창: 실제 연결의 상태(읽기만)", { done in self.settings(done) }),
            ("열기 요청: 폴더 열기(Dock에 놓기·open -a와 같은 경로) → 새 탭", { done in
                Self.router?.markReady()
                (NSApp.delegate as? AppDelegate)?.application(NSApp, open: [self.url("폴더")])
                self.wait("새 탭", until: { self.controller.layout.activePane.tabs.count == 2 }) {
                    self.logTabs("폴더 열기 뒤")
                    done()
                }
            }),
            ("열기 요청: Finder에서 보기(파일 두 개) → 새 탭에서 선택", { done in
                Self.router?.openRequests.handle(revealingURLs: [self.url("보고서.txt"), self.url("메모.md")])
                self.wait("선택", until: { self.browser.activeView.selectedItems.count == 2 }) {
                    self.logTabs("보기 뒤")
                    self.capture("open-request")
                    done()
                }
            }),
            ("마지막 창 닫기 → 앱은 남음 → 다시 열기(Dock 클릭과 같은 경로)", { done in self.closeAndReopen(done) }),
        ]
    }

    private func settings(_ done: @escaping () -> Void) {
        guard let router = Self.router else {
            DebugSnapshot.log("  앱 연결이 없음")
            return done()
        }
        let environment = router.settingsEnvironment()
        let terminal = environment.terminal
        DebugSnapshot.log("  터미널: \(terminal.terminalBundleID), 고를 수 있는 앱 \(terminal.availableTerminals.count)개")
        let login = environment.launchAtLogin
        DebugSnapshot.log("  로그인 시 실행: \(login.status), 환경 문제: \(login.environmentProblem ?? "없음")")
        let viewer = environment.defaultViewer.status
        DebugSnapshot.log("  기본 파일 뷰어: 등록됨 \(viewer.isRegistered), 일부 \(viewer.isPartial), NSFileViewer \(viewer.fileViewerBundleID ?? "없음(Finder)"), 폴더 앱 \(viewer.folderHandlerBundleID ?? "?")")
        for action in HotKeyAction.allCases {
            DebugSnapshot.log("  전역 단축키 \(action.title): \(environment.hotKeys.combination(for: action)?.displayString ?? "없음")")
        }
        let search = environment.search
        DebugSnapshot.log("  검색: \(search.indexStatusText), 제외 폴더 \(search.excludedFolders.count)개")
        DebugSnapshot.log("  모양: \(environment.appearance.appearanceMode.title), 테마 \(environment.appearance.themeID.title)")

        let window = router.settingsController
        window.show()
        var tab = 0
        func next() {
            guard tab < 4 else {
                window.close()
                return done()
            }
            window.select(tabAt: tab)
            let names = ["settings-general", "settings-appearance", "settings-hotkeys", "settings-search"]
            after(0.4) {
                DebugSnapshot.log("  설정 탭: \(window.window?.title ?? "")")
                self.capture(names[tab], window: window.window)
                tab += 1
                next()
            }
        }
        next()
    }

    private func closeAndReopen(_ done: @escaping () -> Void) {
        guard let router = Self.router, let coordinator = router.coordinator,
              let delegate = NSApp.delegate as? AppDelegate else { return done() }
        let closedLayout = controller.layout
        logTabs("닫기 전")
        controller.close()
        let keepsRunning = !delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp)
        DebugSnapshot.log("  닫은 뒤: 창 \(coordinator.controllers.count)개, 앱 \(keepsRunning ? "계속 실행" : "종료"), 마지막으로 닫은 창 \(coordinator.lastClosedWindow == nil ? "없음" : "기억함"), 저장할 상태에 포함 \(coordinator.currentState.lastClosedWindow != nil)")
        _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
        guard let reopened = coordinator.controllers.first else {
            DebugSnapshot.log("  다시 열지 못함")
            return done()
        }
        DebugSnapshot.log("  다시 연 창: 탭 \(reopened.layout.panes.flatMap(\.tabs).map { Self.relative($0.url) }), 닫은 창과 같은 배치 \(reopened.layout == closedLayout)")
        _ = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
        DebugSnapshot.log("  한 번 더 다시 열기: 창 \(coordinator.controllers.count)개(새로 만들지 않음)")
        after(0.8) {
            self.capture("reopened", window: reopened.window)
            done()
        }
    }
}

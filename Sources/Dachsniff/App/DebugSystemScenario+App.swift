import AppKit
import DachsniffCore

// MARK: - system-app: 설정 창(실제 연결, 읽기만), 열기 요청, 마지막 창 닫은 뒤 다시 열기

extension DebugSystemScenario {
    func appSteps() -> [Step] {
        [
            ("설정 창: 실제 연결의 상태(읽기만)", { done in self.settings(done) }),
            ("탭 막대 업데이트 표시와 설치 안내", { done in
                #if DEBUG
                self.checkUpdateBadge()
                #endif
                done()
            }),
            ("열린 창에서 메뉴로 테마와 재질 전환", { done in self.switchMaterial(done) }),
            ("Finder 대신 쓰기 안내 창: 실제 연결(읽기만)과 가짜 연결(다 끝난 상태)", { done in self.setupAssistant(done) }),
            ("Dachsniff에 관하여", { done in
                let before = Set(NSApp.windows.map(ObjectIdentifier.init))
                (NSApp.delegate as? AppDelegate)?.showAbout(nil)
                self.after(0.4) {
                    let panel = NSApp.windows.first { !before.contains(ObjectIdentifier($0)) }
                    self.capture("about", window: panel)
                    panel?.close()
                    done()
                }
            }),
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
        DebugSnapshot.log("  모양: \(environment.appearance.appearanceMode.title), 테마 \(environment.appearance.themeID.title), 재질 \(environment.appearance.material.title)")

        let window = router.settingsController
        window.show()
        var tab = 0
        func next() {
            guard tab < 4 else {
                window.select(tabAt: 0)
                (NSApp.delegate as? AppDelegate)?.showSearchSettings(nil)
                DebugSnapshot.log("  검색 설정 바로 열기: \(window.window?.title == "검색")")
                window.close()
                return done()
            }
            window.select(tabAt: tab)
            let names = ["settings-general", "settings-appearance", "settings-hotkeys", "settings-search"]
            self.after(0.4) {
                DebugSnapshot.log("  설정 탭: \(window.window?.title ?? "")")
                self.capture(names[tab], window: window.window)
                if tab == 1, let panel = window.window, ThemeManager.shared.usesGlassMaterial {
                    self.checkGlassControls(in: panel)
                }
                tab += 1
                next()
            }
        }
        next()
    }

    /// 실제 조절기와 복원 단추를 거쳐 스냅샷 전용 설정과 미리보기가 함께 바뀌는지 확인한다.
    private func checkGlassControls(in panel: NSWindow) {
        func control(_ id: String, in view: NSView?) -> NSControl? {
            guard let view else { return nil }
            if view.identifier?.rawValue == id { return view as? NSControl }
            for child in view.subviews {
                if let found = control(id, in: child) { return found }
            }
            return nil
        }
        let manager = ThemeManager.shared
        let original = manager.glass
        defer { manager.glass = original }
        guard let transparency = control("glass.transparency", in: panel.contentView) as? NSSlider,
              let tint = control("glass.tint", in: panel.contentView) as? NSSlider,
              let reset = control("glass.reset", in: panel.contentView) as? NSButton else {
            return DebugSnapshot.log("  유리 조절기 없음")
        }
        for (slider, value) in [(transparency, 15), (tint, 85)] {
            slider.integerValue = value
            slider.sendAction(slider.action, to: slider.target)
        }
        let saved = ThemeSettingsStore(defaults: AppStorage.defaults).glass
        DebugSnapshot.log("  유리 조절 저장: \(saved == GlassAppearance(transparency: 15, tint: 85))")
        capture("glass-controls", window: panel)
        capture("glass-tinted")
        reset.performClick(nil)
        DebugSnapshot.log("  유리 기본값 복원: \(manager.glass == .standard && !reset.isEnabled)")
    }

    /// 스냅샷 전용 저장소에서 색과 재질을 따로 바꾼 뒤 원래 조합으로 돌린다.
    private func switchMaterial(_ done: @escaping () -> Void) {
        let manager = ThemeManager.shared
        let original = (manager.themeID, manager.material)
        let quick = ThemeMenu.quickMenu()
        let view = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.title == "보기" }
        let material = view?.item(withTitle: "재질")?.submenu
        let theme: ThemeID = original.0 == .vintage ? .iris : .vintage

        func select(_ value: String, in menu: NSMenu?) {
            guard let menu, let entry = menu.items.first(where: { $0.representedObject as? String == value }),
                  let action = entry.action else {
                DebugSnapshot.log("  메뉴 항목 없음: \(value)")
                return
            }
            let sent = NSApp.sendAction(action, to: entry.target, from: entry)
            menu.update()
            DebugSnapshot.log("  \(entry.title) 선택: \(sent), 체크: \(entry.state == .on)")
        }
        select(theme.rawValue, in: quick)
        select(ThemeMaterial.liquid.rawValue, in: material)
        after(0.3) {
            self.capture("liquid")
            select(ThemeMaterial.solid.rawValue, in: material)
            self.after(0.3) {
                self.capture("solid")
                select(original.0.rawValue, in: quick)
                select(original.1.rawValue, in: material)
                done()
            }
        }
    }

    /// 처음 실행 때만 뜨는지(두 번째는 뜨지 않음), 실제 상태로 그린 창, 단추를 누르기 전에 보이는 상태.
    /// 실제 연결의 단추는 누르지 않는다(시스템 설정을 바꾸거나 시스템 설정 앱을 열기 때문).
    private func setupAssistant(_ done: @escaping () -> Void) {
        guard let router = Self.router else { return done() }
        let defaults = AppStorage.defaults
        DebugSnapshot.log("  처음 실행 전 표시 기록: \(defaults.bool(forKey: SetupAssistantWindowController.shownKey))")
        router.showSetupAssistantOnFirstLaunch(defaults: defaults)
        let first = router.setupController.window?.isVisible == true
        router.setupController.close()
        router.showSetupAssistantOnFirstLaunch(defaults: defaults)
        let second = router.setupController.window?.isVisible == true
        DebugSnapshot.log("  처음 실행: 창 \(first ? "뜸" : "안 뜸"), 두 번째 실행: 창 \(second ? "뜸" : "안 뜸")")
        router.showSetupAssistant()
        let disk = FullDiskAccessService().isGranted
        DebugSnapshot.log("  실제 상태: 전체 디스크 접근 권한 \(disk ? "있음" : "없음")")
        after(0.5) {
            self.capture("setup", window: router.setupController.window)
            router.setupController.close()
            var fake = SettingsPreviewData.environment()
            fake.launchAtLogin = { let f = SettingsPreviewData.FakeLaunchAtLogin(); f.environmentProblem = nil; return f }()
            let fakeController = SetupAssistantWindowController(environment: fake)
            fakeController.show()
            self.after(0.4) {
                self.capture("setup-todo", window: fakeController.window)
                Task { @MainActor in
                    try? await fake.defaultViewer.register()
                    try? fake.launchAtLogin.enable()
                    fake.fullDiskAccess.openSystemSettings()
                    fakeController.refresh()
                    self.after(0.4) {
                        self.capture("setup-done", window: fakeController.window)
                        fakeController.close()
                        done()
                    }
                }
            }
        }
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

import AppKit
import FinderPlusCore

// MARK: - `views` 시나리오의 단계
//
// 기대:
// - 네 보기 방식을 메뉴(⌘1–⌘4)로 바꿔도 선택(사진 폴더의 바다.png·산.png)이 그대로다. 임시 트리는 홈 밖이라
//   컬럼 보기는 볼륨 맨 위(/)부터 사진까지의 컬럼을 보여 주고 맨 오른쪽(사진)이 보이게 스크롤한다.
// - 폴더별 보기 기억: 사진=아이콘으로 바꾸고 다른 폴더(문서)로 가면 기본(목록), 뒤로 오면 아이콘. "기본값으로 사용"
//   뒤 기억 없는 폴더(음악)도 아이콘, "이 폴더 초기화"는 사진의 기억(아이콘 크기)을 지운다.
// - 그룹(종류): 목록은 머리글 줄, 아이콘은 구간 머리글. 컬럼·갤러리에서는 그룹 메뉴가 꺼진다.
// - 미리보기 패널(⇧⌘P)이 선택을 따라간다. 컬럼 보기에서는 미리보기 컬럼이 같은 설정을 따른다.
// - 컬럼 보기에서 검색하면 결과 동안 목록으로 보이고, 검색을 닫으면 컬럼으로 돌아온다.
// - 숨김 파일 보기는 아이콘 보기에서도 숨김 폴더·파일을 보여 준다. 경로 자동완성은 Tab으로 채우고 Return으로 간다.

extension DebugViewScenario {
    private static let viewMenus: [(String, Selector, Int, String?)] = [
        ("아이콘", #selector(BrowserViewController.selectViewMode(_:)), 1, nil),
        ("목록", #selector(BrowserViewController.selectViewMode(_:)), 2, nil),
        ("컬럼", #selector(BrowserViewController.selectViewMode(_:)), 3, nil),
        ("갤러리", #selector(BrowserViewController.selectViewMode(_:)), 4, nil),
        ("종류로 묶기", #selector(BrowserViewController.selectGrouping(_:)), 0, Grouping.kind.rawValue),
        ("크게", #selector(BrowserViewController.increaseIconSize(_:)), 0, nil),
        ("미리보기", #selector(BrowserViewController.togglePreviewPane(_:)), 0, nil),
    ]

    func viewSteps() -> [Step] {
        [
            ("트리 맨 위: 기본 보기(목록), 숨김 항목은 보이지 않음", { next in
                self.logView()
                self.logMenus(Self.viewMenus)
                next()
            }),
            ("사진 폴더로 가서 바다.png·산.png 선택", { next in
                self.browser.navigate(to: self.folder("사진"))
                self.after(0.5) {
                    self.select(["바다.png", "산.png"])
                    self.logView()
                    self.capture("list")
                    next()
                }
            }),
            ("⌘1 아이콘 보기: 선택 유지", { next in
                self.switchMode(.icon)
                self.logView()
                self.logMenus(Self.viewMenus)
                self.after(1.5) { self.capture("icon"); next() }
            }),
            ("⌘4 갤러리 보기: 선택 유지, 그룹 메뉴 꺼짐", { next in
                self.switchMode(.gallery)
                self.logView()
                self.logMenus(Self.viewMenus)
                self.after(2.0) { self.capture("gallery"); next() }
            }),
            ("⌘3 컬럼 보기: 선택 유지(사진 컬럼)", { next in
                self.switchMode(.column)
                self.after(0.8) {
                    self.logView()
                    self.capture("column")
                    next()
                }
            }),
            ("컬럼에서 도시.png 하나만 고른 뒤 ⌘2 목록: 그 선택이 목록으로", { next in
                self.select(["도시.png"])
                self.switchMode(.list)
                self.after(0.4) { self.logView(); next() }
            }),
            ("폴더별 기억: 사진=아이콘(크게) → 문서로 이동(기본 목록) → 뒤로(아이콘)", { next in
                self.switchMode(.icon)
                self.menu(#selector(BrowserViewController.increaseIconSize(_:)))
                DebugSnapshot.log("  사진 아이콘 크기: \(Int(self.browser.viewSettings.iconSize))")
                self.browser.navigate(to: self.folder("문서"))
                self.after(0.5) {
                    self.logView("문서")
                    self.browser.goBack(nil)
                    self.after(0.6) {
                        self.logView("사진(뒤로)")
                        DebugSnapshot.log("  사진 아이콘 크기: \(Int(self.browser.viewSettings.iconSize))")
                        next()
                    }
                }
            }),
            ("보기 옵션(⌘J) → \"기본값으로 사용\" → 음악(기억 없음)도 아이콘", { next in
                self.menu(#selector(BrowserViewController.toggleViewOptions(_:)))
                guard let panel = ViewOptionsCoordinator.shared.panelForTesting else {
                    DebugSnapshot.log("  보기 옵션 패널 없음")
                    return next()
                }
                DebugSnapshot.log("  패널: \(panel.window?.title ?? "") 보임 \(panel.isShown), 아이콘 크기 \(Int(panel.settings.iconSize))")
                if let window = panel.window { DebugSnapshot.capture(window, name: "options") }
                panel.onUseAsDefaults?(panel.settings)
                self.browser.navigate(to: self.folder("음악"))
                self.after(0.5) {
                    self.logView("음악")
                    DebugSnapshot.log("  패널 대상: \(panel.window?.title ?? "")")
                    next()
                }
            }),
            ("사진으로 돌아가 ⌘+ 뒤 \"이 폴더 초기화\": 기억을 지우고 새 기본(아이콘, 기본으로 삼을 때의 크기)을 따름", { next in
                self.browser.navigate(to: self.folder("사진"))
                self.after(0.5) {
                    guard let panel = ViewOptionsCoordinator.shared.panelForTesting else { return next() }
                    self.menu(#selector(BrowserViewController.increaseIconSize(_:)))
                    DebugSnapshot.log("  사진 아이콘 크기: \(Int(self.browser.viewSettings.iconSize)), 패널 크기: \(Int(panel.settings.iconSize))")
                    panel.onResetFolder?()
                    self.logView("사진(초기화)")
                    DebugSnapshot.log("  사진 아이콘 크기: \(Int(self.browser.viewSettings.iconSize)), 패널 크기: \(Int(panel.settings.iconSize))")
                    self.menu(#selector(BrowserViewController.toggleViewOptions(_:)))
                    next()
                }
            }),
            ("그룹(종류): 목록은 머리글 줄", { next in
                self.switchMode(.list)
                self.menu(#selector(BrowserViewController.selectGrouping(_:)), value: Grouping.kind.rawValue)
                self.after(0.3) {
                    self.logView()
                    self.capture("list-grouped")
                    next()
                }
            }),
            ("그룹(종류): 아이콘은 구간 머리글, 정렬 크기 내림차순", { next in
                self.switchMode(.icon)
                self.menu(#selector(BrowserViewController.selectSortKey(_:)), value: SortKey.size.rawValue)
                self.logView()
                self.logMenus(Self.viewMenus)
                self.after(1.2) {
                    self.capture("icon-grouped")
                    self.menu(#selector(BrowserViewController.selectGrouping(_:)), value: Grouping.none.rawValue)
                    self.menu(#selector(BrowserViewController.selectSortKey(_:)), value: SortKey.name.rawValue)
                    next()
                }
            }),
            ("미리보기 패널(⇧⌘P): 목록에서 바다.png를 따라감", { next in
                self.switchMode(.list)
                self.select(["바다.png"])
                self.menu(#selector(BrowserViewController.togglePreviewPane(_:)))
                self.after(1.5) {
                    let shown = self.browser.content.previewPane?.shownURLs.map(Self.relative) ?? []
                    DebugSnapshot.log("  미리보기 패널: \(self.browser.content.isPreviewVisible ? "보임" : "숨김"), 보여 주는 것 \(shown)")
                    self.capture("preview")
                    self.select(["산.png"])
                    self.after(0.6) {
                        let next2 = self.browser.content.previewPane?.shownURLs.map(Self.relative) ?? []
                        DebugSnapshot.log("  선택을 바꾼 뒤: \(next2)")
                        next()
                    }
                }
            }),
            ("컬럼 보기에서는 같은 설정이 미리보기 컬럼(패널은 접힘)", { next in
                self.switchMode(.column)
                self.after(0.8) {
                    self.select(["바다.png"])
                    DebugSnapshot.log("  미리보기 패널: \(self.browser.content.isPreviewVisible ? "보임" : "숨김")")
                    self.logView()
                    self.menu(#selector(BrowserViewController.togglePreviewPane(_:)))
                    next()
                }
            }),
        ] + viewStepsContinued()
    }
}

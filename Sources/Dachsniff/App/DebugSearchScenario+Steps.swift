import AppKit
import DachsniffCore

// MARK: - `search` 시나리오의 단계
//
// 기대(색인 결과로만 판단한다):
// - "보고서": 보고서 2024.txt, 주간 보고서.md, 보고서 초안.txt, 옛 보고서(폴더). 숨김 파일은 빠진다.
// - 결과 모드에서는 새 폴더·붙여넣기가 꺼지고 목록 빈 곳에 놓을 폴더가 없다. 선택 기반 명령은 켜진다.
// - 복제한 항목은 결과에 붙어 선택되고, 휴지통으로 보내면 결과에서 빠진다.
// - Esc는 폴더 목록과 그 전 선택("사진")으로 돌아간다. 다른 탭은 검색 상태를 같이 쓰지 않는다.
// - 상위 폴더에서 보기·폴더 열기는 검색을 끝내고 그 폴더로 간다. 퀵서치의 ⌘Return·폴더 Return은 활성 칸에서 연다.

extension DebugSearchScenario {
    private static let menuChecks: [(String, Selector)] = [
        ("새 폴더", #selector(BrowserViewController.newFolderInCurrentDirectory(_:))),
        ("붙여넣기", #selector(BrowserViewController.paste(_:))),
        ("열기", #selector(BrowserViewController.openSelection(_:))),
        ("복사하기", #selector(BrowserViewController.copy(_:))),
        ("휴지통으로 이동", #selector(BrowserViewController.moveSelectedItemsToTrash(_:))),
        ("경로 복사", #selector(BrowserViewController.copyPath(_:))),
        ("상위 폴더에서 보기", #selector(BrowserViewController.revealInEnclosingFolder(_:))),
        ("뒤로", #selector(BrowserViewController.goBack(_:))),
    ]

    func makeSteps() -> [(title: String, action: (@escaping () -> Void) -> Void)] {
        [
            ("색인(임시 폴더만)이 준비될 때까지 기다림", { next in
                guard self.searchIndex?.status.state == .idle, self.searchIndex?.isStarted == false else {
                    DebugSnapshot.log("확인 실패 · 퀵서치 전 색인이 시작됨")
                    return next()
                }
                Self.quickSearch?.show(activate: false)
                Self.quickSearch?.close()
                self.wait("색인 준비", until: { self.searchIndex?.status.state == .ready }) {
                    let status = self.searchIndex?.status
                    DebugSnapshot.log("  색인 루트: \(self.searchIndex?.engine.configuration.roots.joined(separator: ", ") ?? "없음"), 항목 \(status?.entryCount ?? 0)개")
                    next()
                }
            }),
            ("폴더 목록에서 \"사진\"을 고르고 \"메모.txt\"를 복사해 둠(⌘C)", { next in
                self.select(["메모.txt"])
                self.browser.copy(nil)
                self.select(["사진"])
                self.logList()
                self.logMenus(Self.menuChecks)
                next()
            }),
            ("⌘F → \"보고서\" (현재 폴더, 이름만)", { next in
                self.browser.findInPane(nil)
                DebugSnapshot.log("  막대: \(self.browser.isSearchBarVisible ? "보임" : "숨김"), 포커스: \(self.focusDescription)")
                self.type("보고서")
                DebugSnapshot.log("  색인 병합: \(self.browser.search.request?.usesIndex == true ? "함" : "안 함")")
                self.waitForResults(atLeast: 4) {
                    self.logList("결과")
                    self.logMenus(Self.menuChecks)
                    DebugSnapshot.log("  목록 빈 곳에 놓을 폴더: \(self.browser.interactions.folderURL?.path ?? "없음(놓기 꺼짐)")")
                    next()
                }
            }),
            ("결과에서 \"보고서 초안.txt\" 선택 → 상태 줄에 위치", { next in
                self.select(["보고서 초안.txt"])
                self.logList("결과")
                self.logMenus(Self.menuChecks)
                DebugSnapshot.capture(self.controller.window, name: "results")
                next()
            }),
            ("결과 항목 복제(⌘D)", { next in
                self.browser.duplicateSelectedItems(nil)
                self.waitForOperations {
                    self.logList("결과")
                    next()
                }
            }),
            ("복제본을 휴지통으로(⌘⌫)", { next in
                self.browser.moveSelectedItemsToTrash(nil)
                self.waitForOperations {
                    self.logList("결과")
                    next()
                }
            }),
            ("⌘R(다시 묻기): 선택과 결과 유지", { next in
                self.select(["주간 보고서.md"])
                self.browser.reloadDirectory(nil)
                self.waitForResults(atLeast: 4) {
                    self.logList("결과")
                    next()
                }
            }),
            ("새 탭(⌘T): 검색 상태는 탭마다 따로", { next in
                let searchTab = self.controller.layout.activeTab.id
                self.controller.newBrowserTab(nil)
                self.after(0.5) {
                    self.logList("새 탭")
                    DebugSnapshot.log("  새 탭 막대: \(self.browser.isSearchBarVisible ? "보임" : "숨김")")
                    self.controller.selectTab(searchTab)
                    self.logList("검색 탭")
                    next()
                }
            }),
            ("\"내용 포함\"을 켜면 색인을 쓰지 않음(Spotlight만, 결과는 확인하지 않음) → 다시 끔", { next in
                self.type("보고서", includesContent: true)
                DebugSnapshot.log("  색인 병합: \(self.browser.search.request?.usesIndex == true ? "함" : "안 함")")
                self.after(1.0) {
                    DebugSnapshot.log("  Spotlight 결과 \(self.browser.search.results.count)개(임시 폴더라 믿지 않음)")
                    self.type("보고서")
                    self.waitForResults(atLeast: 4) { next() }
                }
            }),
            ("Esc(목록에서): 폴더 목록과 그 전 선택으로", { next in
                self.browser.focus()
                let handled = self.browser.activeView.onCancel?() ?? false
                self.after(0.5) {
                    DebugSnapshot.log("  Esc 처리: \(handled ? "예" : "아니오"), 막대: \(self.browser.isSearchBarVisible ? "보임" : "숨김")")
                    self.logList()
                    self.logMenus(Self.menuChecks)
                    next()
                }
            }),
            ("⌘F → \"회의록\" → 상위 폴더에서 보기", { next in
                self.browser.findInPane(nil)
                self.type("회의록")
                self.waitForResults(atLeast: 1) {
                    self.select(["회의록.md"])
                    self.browser.revealInEnclosingFolder(nil)
                    self.after(0.5) {
                        DebugSnapshot.log("  막대: \(self.browser.isSearchBarVisible ? "보임" : "숨김")")
                        self.logList()
                        next()
                    }
                }
            }),
            ("⌘F → \"자료\"(폴더) → 열기: 그 폴더로 가고 검색이 끝남, 뒤로", { next in
                self.browser.findInPane(nil)
                self.type("자료")
                self.waitForResults(atLeast: 1) {
                    self.logList("결과")
                    self.select(["자료"])
                    self.browser.openSelection(nil)
                    self.after(0.5) {
                        self.logList()
                        self.browser.goBack(nil)
                        self.after(0.5) {
                            self.logList("뒤로 뒤")
                            next()
                        }
                    }
                }
            }),
            ("퀵서치 창 \"보고서 2024\" → ⌘Return(탐색 창에서 보기)", { next in
                guard let quickSearch = Self.quickSearch else {
                    DebugSnapshot.log("  퀵서치 창 없음")
                    return next()
                }
                quickSearch.show(query: "보고서 2024", activate: false)
                self.after(0.8) {
                    DebugSnapshot.log("  퀵서치 상태 줄: \(quickSearch.statusSummary), 결과 \(quickSearch.resultHits.map(\.name))")
                    DebugSnapshot.capture(quickSearch.window, name: "quicksearch")
                    if let hit = quickSearch.resultHits.first { quickSearch.onReveal?(hit.url) }
                    quickSearch.close()
                    self.after(0.5) {
                        if !quickSearch.resultHits.isEmpty { DebugSnapshot.log("확인 실패 · 닫힌 퀵서치 결과 보관") }
                        self.logList()
                        next()
                    }
                }
            }),
            ("퀵서치에서 폴더 \"옛 보고서\" Return(그 폴더 열기)", { next in
                guard let quickSearch = Self.quickSearch else { return next() }
                quickSearch.show(query: "옛 보고서", activate: false)
                self.after(0.8) {
                    if let hit = quickSearch.resultHits.first(where: \.isDirectory) { quickSearch.onOpenFolder?(hit.url) }
                    quickSearch.close()
                    self.after(0.5) {
                        if !quickSearch.resultHits.isEmpty { DebugSnapshot.log("확인 실패 · 닫힌 퀵서치 결과 보관") }
                        self.logList()
                        next()
                    }
                }
            }),
            ("마지막: 위로 두 번 가서 ⌘F → \"보고서\", 결과에서 \"옛 보고서\" 선택(이 상태로 찍음)", { next in
                self.browser.goUp(nil)
                self.browser.goUp(nil)
                self.after(0.5) {
                    self.browser.findInPane(nil)
                    self.type("보고서")
                    self.waitForResults(atLeast: 4) {
                        self.select(["옛 보고서"])
                        self.logList("결과")
                        next()
                    }
                }
            }),
        ]
    }

    private var focusDescription: String {
        guard let responder = controller.window?.firstResponder else { return "없음" }
        if let textView = responder as? NSTextView, textView.delegate is NSSearchField { return "검색 필드" }
        return String(describing: Swift.type(of: responder))
    }

    func after(_ seconds: TimeInterval, _ body: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body)
    }
}

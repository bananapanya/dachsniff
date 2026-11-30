import AppKit
import FinderPlusCore

// MARK: - `views-live` 시나리오: 실시간 갱신
//
// 앱 몰래(FileManager로 직접) 파일을 만들고·이름을 바꾸고·지운 뒤, 감시자가 알려 화면이 바뀔 때까지 기다려 적는다.
// 기대:
// - 목록: 바뀐 행만 끼우고 지운다(다시 그리기 횟수 "행"), 선택과 스크롤 위치가 그대로다. 숨김 파일이 생기는 것처럼
//   보이는 것이 바뀌지 않으면 다시 그리지 않는다("그대로"). 이름을 고치는 동안 온 변경은 끝난 뒤 반영한다.
// - 아이콘 보기도 같은 폴더를 고친다. 컬럼 보기는 가장 깊은 컬럼이 아닌 앞 컬럼의 폴더가 바뀌어도 그 컬럼이 바뀐다.

extension DebugViewScenario {
    private var liveFolder: URL { folder("라이브") }

    func liveSteps() -> [Step] {
        [
            ("라이브 폴더(파일 60개)를 목록으로 열고 아래로 스크롤, 항목 30 선택", { next in
                let fileManager = FileManager.default
                try? fileManager.createDirectory(at: self.liveFolder, withIntermediateDirectories: true)
                for index in 1...60 {
                    let name = String(format: "항목 %02d.txt", index)
                    try? "\(index)\n".write(to: self.liveFolder.appendingPathComponent(name), atomically: true, encoding: .utf8)
                }
                self.browser.navigate(to: self.liveFolder)
                self.after(0.6) {
                    self.select(["항목 30.txt"])
                    self.list?.tableView.scrollRowToVisible(45)
                    self.logLive()
                    next()
                }
            }),
            ("몰래 \"가 새 파일.txt\" 만들기 → 행 하나 끼움, 선택·스크롤 그대로", { next in
                self.touch("가 새 파일.txt")
                self.waitForItem("가 새 파일.txt", present: true) { self.logLive(); next() }
            }),
            ("몰래 이름 바꾸기 \"가 새 파일.txt\" → \"나 바뀐 이름.txt\"", { next in
                try? FileManager.default.moveItem(at: self.liveFolder.appendingPathComponent("가 새 파일.txt"),
                                                  to: self.liveFolder.appendingPathComponent("나 바뀐 이름.txt"))
                self.waitForItem("나 바뀐 이름.txt", present: true) { self.logLive(); next() }
            }),
            ("몰래 지우기 \"항목 01.txt\"", { next in
                try? FileManager.default.removeItem(at: self.liveFolder.appendingPathComponent("항목 01.txt"))
                self.waitForItem("항목 01.txt", present: false) { self.logLive(); next() }
            }),
            ("몰래 숨김 파일 만들기 → 보이는 것이 같아 다시 그리지 않음", { next in
                self.touch(".숨김 임시")
                self.after(1.0) { self.logLive(); next() }
            }),
            ("이름 변경(F2) 중에 몰래 파일 만들기 → 편집 유지, Esc 뒤 반영", { next in
                self.select(["항목 30.txt"])
                self.browser.renameSelectedItem(nil)
                self.touch("다 편집 중 생김.txt")
                self.after(1.0) {
                    self.logRenameField()
                    let shown = self.browser.activeView.items.contains { $0.name == "다 편집 중 생김.txt" }
                    DebugSnapshot.log("  편집 중 목록에 보임: \(shown)")
                    self.browser.interactions.renameController.cancel()
                    self.after(0.3) { self.logLive(); next() }
                }
            }),
            ("아이콘 보기: 몰래 \"라 아이콘.txt\" 만들기", { next in
                self.switchMode(.icon)
                self.after(0.4) {
                    self.select(["항목 30.txt"])
                    self.touch("라 아이콘.txt")
                    self.waitForItem("라 아이콘.txt", present: true) {
                        self.logView()
                        self.capture("live-icon")
                        next()
                    }
                }
            }),
            ("컬럼 보기: 라이브 안의 하위 폴더로 들어간 뒤, 앞 컬럼(라이브)에 몰래 파일 만들기", { next in
                try? FileManager.default.createDirectory(at: self.liveFolder.appendingPathComponent("하위"), withIntermediateDirectories: true)
                self.browser.navigate(to: self.liveFolder.appendingPathComponent("하위", isDirectory: true))
                self.after(0.6) {
                    self.switchMode(.column)
                    self.after(0.8) {
                        DebugSnapshot.log("  지켜보는 폴더: \(self.browser.watcher.watchedPaths.map { Self.relative(URL(fileURLWithPath: $0)) }.suffix(2))")
                        self.touch("마 컬럼.txt")
                        self.wait("앞 컬럼에 나타남", until: { self.liveColumnItems.contains("마 컬럼.txt") }) {
                            DebugSnapshot.log("  라이브 컬럼에 보임: \(self.liveColumnItems.contains("마 컬럼.txt")), 현재 폴더 \(Self.relative(self.browser.currentURL))")
                            self.logView()
                            self.capture("live-column")
                            next()
                        }
                    }
                }
            }),
        ]
    }

    // MARK: - 도움

    private var list: FileListViewController? { browser.activeView as? FileListViewController }

    private var liveColumnItems: [String] {
        guard let columns = browser.activeView as? ColumnViewController,
              let column = columns.columns.first(where: { ColumnChain.isSame($0.directory, liveFolder) }) else { return [] }
        return column.items.map { $0.name.precomposedStringWithCanonicalMapping }
    }

    private func touch(_ name: String) {
        try? "새 내용\n".write(to: liveFolder.appendingPathComponent(name), atomically: false, encoding: .utf8)
    }

    private func waitForItem(_ name: String, present: Bool, then: @escaping () -> Void) {
        wait("\(name) \(present ? "나타남" : "사라짐")", until: {
            self.browser.activeView.items.contains { $0.name.precomposedStringWithCanonicalMapping == name } == present
        }, then: then)
    }

    /// 목록 보기의 항목 수, 선택, 스크롤 위치, 다시 그린 방식(그대로/행/전체).
    private func logLive() {
        guard let list else { return logView() }
        let origin = list.tableView.enclosingScrollView?.contentView.bounds.origin.y ?? -1
        let selected = list.selectedItems.map(\.name).joined(separator: ", ")
        let counts = list.refreshCounts
        let names = list.items.prefix(4).map(\.name).joined(separator: ", ")
        DebugSnapshot.log("  항목 \(list.itemCount)개 [\(names), …], 선택 [\(selected)], 스크롤 y \(Int(origin))")
        DebugSnapshot.log("  같은 폴더를 다시 받은 횟수: 그대로 \(counts.unchanged), 행 \(counts.rowUpdates), 전체 \(counts.reloads)")
    }
}

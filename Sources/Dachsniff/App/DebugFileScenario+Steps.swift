import AppKit
import DachsniffCore

// MARK: - 시나리오 단계
//
// 단계 하나는 메뉴 명령 하나(또는 확인 하나)다. 단계가 끝나면 큐가 비고 목록을 다시 읽을 때까지 기다린다.
// 칸 번호: 0 = 원본, 1 = 대상(`files-sequence`만).

extension DebugFileScenario {
    typealias Step = (title: String, action: () -> Void)

    // MARK: - files-rename

    func renameSteps() -> [Step] {
        [
            ("보고서.txt 선택 → 이름 변경(F2)", { [self] in
                select(["보고서.txt"], in: 0)
                logMenu(#selector(BrowserViewController.renameSelectedItem(_:)), title: "이름 변경", in: 0)
                browser(0).renameSelectedItem(nil)
            }),
            ("입력란 확인 → Esc(취소)", { [self] in
                logRenameField(0)
                browser(0).interactions.renameController.cancel()
            }),
            ("새 폴더(⇧⌘N)", { [self] in
                logListing(0)
                logMenu(#selector(BrowserViewController.newFolderInCurrentDirectory(_:)), title: "새 폴더", in: 0)
                browser(0).newFolderInCurrentDirectory(nil)
            }),
            ("새 폴더가 선택되고 이름 입력란이 열렸는지", { [self] in
                logRenameField(0)
                logListing(0)
            }),
        ]
    }

    // MARK: - files-cut

    func cutSteps() -> [Step] {
        [
            ("b.txt·c.txt 선택 → 오려두기(⌘X)", { [self] in
                select(["b.txt", "c.txt"], in: 0)
                logMenu(#selector(BrowserViewController.cut(_:)), title: "오려두기", in: 0)
                browser(0).cut(nil)
            }),
            ("잘라낸 항목이 흐리게(~) 그려졌는지, 클립보드", { [self] in
                let names = operations.pasteboard.fileURLs.map(\.lastPathComponent)
                DebugSnapshot.log("  클립보드 파일: [\(names.joined(separator: ", "))], 잘라냄: \(operations.pasteboard.hasCutItems)")
                logListing(0)
                logMenu(#selector(BrowserViewController.paste(_:)), title: "붙여넣기", in: 0)
                logMenu(#selector(BrowserViewController.moveCopiedItemsHere(_:)), title: "항목을 여기로 이동", in: 0)
                // 선택을 옮겨도 흐린 표시는 남는다(찍을 때 흐린 항목이 선택 강조에 가리지 않게).
                select(["a.txt"], in: 0)
            }),
        ]
    }

    // MARK: - files-sequence

    func sequenceSteps() -> [Step] {
        let undo = #selector(BrowserViewController.undo(_:))
        let redo = #selector(BrowserViewController.redo(_:))
        return [
            ("원본 a.txt 복사하기(⌘C) → 대상에 붙여넣기(⌘V)", { [self] in
                activate(0)
                select(["a.txt"], in: 0)
                browser(0).copy(nil)
                activate(1)
                logMenu(#selector(BrowserViewController.paste(_:)), title: "붙여넣기", in: 1)
                browser(1).paste(nil)
            }),
            ("원본 b.txt 오려두기(⌘X) → 대상에 붙여넣기(⌘V)", { [self] in
                logListing(0); logListing(1)
                activate(0)
                select(["b.txt"], in: 0)
                browser(0).cut(nil)
                logListing(0)
                activate(1)
                browser(1).paste(nil)
            }),
            ("대상 a.txt 복제(⌘D)", { [self] in
                logListing(0); logListing(1)
                logMenu(#selector(BrowserViewController.moveCopiedItemsHere(_:)), title: "항목을 여기로 이동", in: 1)
                select(["a.txt"], in: 1)
                browser(1).duplicateSelectedItems(nil)
            }),
            ("대상 a.txt 가상본 만들기(⌃⌘A)", { [self] in
                select(["a.txt"], in: 1)
                browser(1).makeAliasOfSelectedItems(nil)
            }),
            ("대상 a.txt·b.txt 압축", { [self] in
                select(["a.txt", "b.txt"], in: 1)
                logMenu(#selector(BrowserViewController.compressSelectedItems(_:)), title: "압축", in: 1)
                browser(1).compressSelectedItems(nil)
            }),
            ("대상 a 복사본.txt 휴지통으로 이동(⌘⌫)", { [self] in
                logListing(1)
                select(["a 복사본.txt"], in: 1)
                browser(1).moveSelectedItemsToTrash(nil)
            }),
            ("실행 취소(⌘Z): 휴지통에서 되돌림", { [self] in
                logListing(1)
                logMenu(undo, title: "실행 취소", in: 1)
                browser(1).undo(nil)
            }),
            ("실행 취소(⌘Z): 압축", { [self] in
                logListing(1)
                logMenu(undo, title: "실행 취소", in: 1)
                browser(1).undo(nil)
            }),
            ("실행 취소(⌘Z): 가상본", { [self] in
                logMenu(undo, title: "실행 취소", in: 1)
                browser(1).undo(nil)
            }),
            ("실행 복귀(⇧⌘Z): 가상본", { [self] in
                logListing(1)
                logMenu(redo, title: "실행 복귀", in: 1)
                browser(1).redo(nil)
            }),
            ("대상 a.txt 이름 변경(F2)", { [self] in
                logListing(1)
                select(["a.txt"], in: 1)
                browser(1).renameSelectedItem(nil)
            }),
            ("“a.md” 입력 → Return (확장자 변경 확인)", { [self] in
                logRenameField(1)
                browser(1).interactions.renameController.submit("a.md")
            }),
            ("확인 시트에서 “.md” 사용", { [self] in
                answerSheet(button: 1)
            }),
            ("대상에 새 폴더(⇧⌘N)", { [self] in
                logListing(1)
                browser(1).newFolderInCurrentDirectory(nil)
            }),
            ("잘못된 이름 “이름/잘못” 입력 → Return", { [self] in
                logRenameField(1)
                browser(1).interactions.renameController.submit("이름/잘못")
            }),
            ("오류 시트 확인 → 다시 편집", { [self] in
                answerSheet(button: 0)
            }),
            ("“결과 폴더” 입력 → Return", { [self] in
                logRenameField(1)
                browser(1).interactions.renameController.submit("결과 폴더")
            }),
            ("원본 폴더 복사하기 → 그 폴더 안으로 들어가 붙여넣기(오류)", { [self] in
                logListing(1)
                activate(0)
                select(["폴더"], in: 0)
                browser(0).copy(nil)
                browser(0).navigate(to: Self.sourceFolder.appendingPathComponent("폴더", isDirectory: true))
                after(0.3) { self.browser(0).paste(nil) }
            }),
            ("오류 알림 확인 → 뒤로", { [self] in
                answerSheet(button: 0)
                browser(0).goBack(nil)
            }),
            ("서로 다른 원본 폴더에서 잘라내기 → 두 항목만 쓰기 금지", { [self] in
                let blocked = Self.sourceFolder.appendingPathComponent("폴더")
                let second = blocked.appendingPathComponent("추가.txt")
                do {
                    try Data("테스트".utf8).write(to: second)
                    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: blocked.path)
                } catch {
                    DebugSnapshot.log("재시도 준비 실패: \(error)")
                    return
                }
                operations.pasteboard.cut([Self.sourceFolder.appendingPathComponent("c.txt"),
                                           blocked.appendingPathComponent("안.txt"), second])
                activate(1)
                browser(1).paste(nil)
                logMenu(#selector(BrowserViewController.paste(_:)), title: "중복 붙여넣기", in: 1)
            }),
            ("실패 항목만 잘라내기 유지 → 쓰기 허용 후 시트에서 재시도", { [self] in
                let blocked = Self.sourceFolder.appendingPathComponent("폴더")
                let pending = operations.pasteboard.pendingTransfer(forceMove: false)
                DebugSnapshot.log("  남은 잘라내기: \(pending?.urls.map(\.lastPathComponent) ?? [])")
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: blocked.path)
                answerSheet(button: 1)
            }),
            ("최종 상태", { [self] in
                DebugSnapshot.log("  재시도 뒤 잘라내기: \(operations.pasteboard.hasCutItems)")
                logListing(0); logListing(1)
                logMenu(undo, title: "실행 취소", in: 1)
                logMenu(redo, title: "실행 복귀", in: 1)
                activate(1)
            }),
        ]
    }

    // MARK: - 도움 함수

    /// 편집 중인 이름 입력란의 글자와 선택 범위.
    func logRenameField(_ index: Int) {
        guard let field = browser(index).interactions.renameController.activeField else {
            DebugSnapshot.log("  이름 입력란: 없음")
            return
        }
        let range = field.currentEditor()?.selectedRange
        let selected = range.map { (field.stringValue as NSString).substring(with: $0) } ?? "?"
        let responder = field.window?.firstResponder === field.currentEditor() ? "포커스 있음" : "포커스 없음"
        DebugSnapshot.log("  이름 입력란: “\(field.stringValue)”, 선택 “\(selected)”, \(responder)")
    }
}

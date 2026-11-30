import AppKit
import FinderPlusCore

// MARK: - `views-files` 시나리오: 아이콘·컬럼 보기에서의 파일 작업, 이름 변경, 잘라내기, 놓기
//
// 기대:
// - 아이콘 보기: 복제 결과가 선택되고, F2는 칸 이름 위에 입력란을 얹어 확장자를 뺀 이름을 고른다. 새 폴더는 만든 뒤
//   이름 입력란이 열린다. ⌘X한 항목은 흐리게(~). 폴더 칸에 놓으면 그 폴더로, 빈 곳에 놓으면 지금 폴더로 옮긴다.
// - 컬럼 보기: 같은 명령이 가장 깊은 컬럼에서 되고 결과가 그 컬럼에서 선택된다. 컬럼의 폴더 행·빈 곳에 놓기도 같다.

extension DebugViewScenario {
    func fileSteps() -> [Step] {
        [
            ("문서 폴더를 아이콘 보기로", { next in
                self.browser.navigate(to: self.folder("문서"))
                self.after(0.4) {
                    self.switchMode(.icon)
                    self.after(0.4) { self.logListing(); next() }
                }
            }),
            ("아이콘: 연간 보고서.txt 복제(⌘D) → 결과 선택", { next in
                self.select(["연간 보고서.txt"])
                self.browser.duplicateSelectedItems(nil)
                self.waitForOperations { self.logListing(); next() }
            }),
            ("아이콘: 복사본 이름 변경(F2) → 입력란 확인 → \"연간 보고서 최종.txt\"", { next in
                self.browser.renameSelectedItem(nil)
                self.logRenameField()
                self.capture("icon-rename")
                self.browser.interactions.renameController.submit("연간 보고서 최종.txt")
                self.waitForOperations { self.logListing(); next() }
            }),
            ("아이콘: 새 폴더(⇧⌘N) → 이름 입력란 → \"새 자료\"", { next in
                self.browser.newFolderInCurrentDirectory(nil)
                self.waitForOperations {
                    self.logRenameField()
                    self.browser.interactions.renameController.submit("새 자료")
                    self.waitForOperations { self.logListing(); next() }
                }
            }),
            ("아이콘: 예산.csv 오려두기(⌘X) → 흐리게", { next in
                self.select(["예산.csv"])
                self.browser.cut(nil)
                self.after(0.3) { self.logListing(); self.capture("icon-cut"); next() }
            }),
            ("아이콘: 예산.csv를 \"보관함\" 칸에 놓기(이동)", { next in
                self.iconDrop("예산.csv", from: "문서", onto: "보관함")
                self.waitForOperations { self.logListing(); next() }
            }),
            ("아이콘: 사진/산.png를 빈 곳에 놓기(이동), 자기 폴더 칸 위에 놓기는 받지 않음", { next in
                self.iconDrop("산.png", from: "사진", onto: nil)
                self.iconDrop("새 자료", from: "문서", onto: "새 자료")
                self.waitForOperations { self.logListing(); next() }
            }),
            ("문서/프로젝트 A로 가서 컬럼 보기(기억이 없는 폴더라 목록으로 열린다)", { next in
                self.browser.navigate(to: self.folder("문서/프로젝트 A"))
                self.after(0.4) {
                    self.switchMode(.column)
                    self.after(0.8) { self.logView(); next() }
                }
            }),
            ("컬럼: 회의록.txt 복제(⌘D) → 결과 선택", { next in
                self.select(["회의록.txt"])
                self.browser.duplicateSelectedItems(nil)
                self.waitForOperations { self.logView(); next() }
            }),
            ("컬럼: 이름 변경(F2) → \"회의록 사본.txt\"", { next in
                self.browser.renameSelectedItem(nil)
                self.logRenameField()
                self.capture("column-rename")
                self.browser.interactions.renameController.submit("회의록 사본.txt")
                self.waitForOperations { self.logView(); next() }
            }),
            ("컬럼: 새 폴더(⇧⌘N) → \"회의 자료\"", { next in
                self.browser.newFolderInCurrentDirectory(nil)
                self.waitForOperations {
                    self.logRenameField()
                    self.browser.interactions.renameController.submit("회의 자료")
                    self.waitForOperations { self.logView(); next() }
                }
            }),
            ("컬럼: 회의록 사본.txt를 \"자료\" 행에 놓기, 사진/도시.png를 컬럼 빈 곳에 놓기", { next in
                self.columnDrop("회의록 사본.txt", from: "문서/프로젝트 A", onto: "자료")
                self.columnDrop("도시.png", from: "사진", onto: nil)
                self.waitForOperations { self.logView(); self.logListing(); next() }
            }),
            ("컬럼: 실행 취소(⌘Z) 두 번", { next in
                self.browser.undo(nil)
                self.waitForOperations {
                    self.browser.undo(nil)
                    self.waitForOperations { self.logListing(); next() }
                }
            }),
        ]
    }

    // MARK: - 가짜 끌기

    private func dragInfo(_ name: String, from folderPath: String) -> DebugDraggingInfo {
        let url = folder(folderPath).appendingPathComponent(name)
        return DebugDraggingInfo(urls: [url], location: .zero, mask: FileDragSupport.sourceOperations,
                                 source: browser.activeView.view, window: controller.window)
    }

    /// 아이콘 보기에 놓기. `target`이 있으면 그 칸 위(`.on`), 없으면 빈 곳(`.before`).
    private func iconDrop(_ name: String, from folderPath: String, onto target: String?) {
        guard let icons = browser.activeView as? FileCollectionController,
              let handler = icons.dragDropDelegate else { return DebugSnapshot.log("  아이콘 보기가 아님") }
        let info = dragInfo(name, from: folderPath)
        let targetPath = target.flatMap { icons.indexPath(for: browser.currentURL.appendingPathComponent($0)) }
        var proposed = NSIndexPath(forItem: targetPath?.item ?? icons.itemCount, inSection: targetPath?.section ?? 0)
        var operation: NSCollectionView.DropOperation = targetPath == nil ? .before : .on
        let result = handler.collectionView?(icons.collectionView, validateDrop: info, proposedIndexPath: &proposed,
                                             dropOperation: &operation) ?? []
        DebugSnapshot.log("  아이콘 놓기 검사(\(target ?? "빈 곳")): \(Self.describe(result))")
        guard !result.isEmpty else { return }
        let accepted = handler.collectionView?(icons.collectionView, acceptDrop: info, indexPath: proposed as IndexPath,
                                               dropOperation: operation) ?? false
        DebugSnapshot.log("  아이콘 놓기 받기: \(accepted)")
    }

    /// 컬럼 보기의 가장 깊은 컬럼에 놓기. `target`이 있으면 그 행 위, 없으면 빈 곳.
    private func columnDrop(_ name: String, from folderPath: String, onto target: String?) {
        guard let columns = browser.activeView as? ColumnViewController, let column = columns.columns.last else {
            return DebugSnapshot.log("  컬럼 보기가 아님")
        }
        let info = dragInfo(name, from: folderPath)
        let row = target.flatMap { column.row(for: column.directory.appendingPathComponent($0)) } ?? column.items.count
        let dropOperation: NSTableView.DropOperation = target == nil ? .above : .on
        let result = column.tableView(column.tableView, validateDrop: info, proposedRow: row, proposedDropOperation: dropOperation)
        DebugSnapshot.log("  컬럼 놓기 검사(\(target ?? "빈 곳")): \(Self.describe(result))")
        guard !result.isEmpty else { return }
        let accepted = column.tableView(column.tableView, acceptDrop: info, row: row, dropOperation: dropOperation)
        DebugSnapshot.log("  컬럼 놓기 받기: \(accepted)")
    }

    static func describe(_ operation: NSDragOperation) -> String {
        if operation.isEmpty { return "받지 않음" }
        if operation.contains(.copy) { return "복사(+ 표시)" }
        if operation.contains(.move) { return "이동" }
        return "기타(\(operation.rawValue))"
    }
}

import AppKit
import DachsniffCore

// MARK: - files-drop
//
// 마우스 없이 놓기 처리를 확인한다: 가짜 끌기 정보(`DebugDraggingInfo`)로 목록·탭·사이드바의
// 검사(validate)와 받기(accept)를 실제 끌기와 같은 메서드로 부른다. 작업은 임시 폴더 안에서만 일어난다.
// 내보내기는 목록이 만든 항목을 임시 클립보드에 쓴다. 실제 마우스 동작과 다른 앱의 응답은 따로 확인한다.

extension DebugFileScenario {
    func dropSteps() -> [Step] {
        let all = FileDragSupport.sourceOperations
        return [
            ("AppKit이 부를 끌어 놓기 메서드가 연결됐는지", { [self] in
                let list = browser(0).listView
                let methods: [(String, Selector)] = [
                    ("끌기 시작", #selector(NSTableViewDataSource.tableView(_:pasteboardWriterForRow:))),
                    ("끌기 시작 알림", #selector(NSTableViewDataSource.tableView(_:draggingSession:willBeginAt:forRowIndexes:))),
                    ("끌기 끝", #selector(NSTableViewDataSource.tableView(_:draggingSession:endedAt:operation:))),
                    ("놓기 검사", #selector(NSTableViewDataSource.tableView(_:validateDrop:proposedRow:proposedDropOperation:))),
                    ("놓기 받기", #selector(NSTableViewDataSource.tableView(_:acceptDrop:row:dropOperation:))),
                ]
                let state = methods.map { "\($0.0) \(list.responds(to: $0.1) ? "있음" : "없음")" }
                DebugSnapshot.log("  목록: \(state.joined(separator: ", "))")
                let types = list.tableView.registeredDraggedTypes.map(\.rawValue).joined(separator: ", ")
                DebugSnapshot.log("  목록이 받는 형식: \(types)")
                checkDragHitTargets(in: list)
                checkDragExport(["보고서.txt"], from: list)
                checkDragExport(["a.txt", "보고서.txt", "폴더"], from: list)
            }),
            ("원본 a.txt → 대상 목록 빈 곳(같은 볼륨: 이동)", { [self] in
                listDrop(["a.txt"], from: 0, to: 1, ontoRow: nil, mask: all)
            }),
            ("원본 c.txt → 원본의 “폴더” 행(이동)", { [self] in
                logListing(0); logListing(1)
                listDrop(["c.txt"], from: 0, to: 0, ontoRow: "폴더", mask: all)
            }),
            ("원본 “폴더” → 자기 행(받지 않아야 함)", { [self] in
                listDrop(["폴더"], from: 0, to: 0, ontoRow: "폴더", mask: all)
            }),
            ("다른 앱에서 복사만 허락한 끌기(⌥와 같음): 원본 보고서.txt → 대상 빈 곳(복사)", { [self] in
                listDrop(["보고서.txt"], from: 0, to: 1, ontoRow: nil, mask: .copy, fromApp: false)
            }),
            ("대상 a.txt → 원본 탭(이동)", { [self] in
                logListing(0); logListing(1)
                tabDrop(["a.txt"], from: 1, ontoTabBar: 0)
            }),
            ("사이드바: 대상을 즐겨찾기에 넣고, 원본 b.txt를 그 행 위에(이동)", { [self] in
                logListing(0); logListing(1)
                controller.favorites.add(Self.targetFolder)
                after(0.2) { self.sidebarDrop(["b.txt"], from: 0, ontoFavorite: Self.targetFolder) }
            }),
            ("사이드바: 원본 “폴더”를 즐겨찾기 사이에(즐겨찾기 추가)", { [self] in
                sidebarDrop(["폴더"], from: 0, ontoFavorite: nil)
            }),
            ("최종 상태", { [self] in
                logListing(0); logListing(1)
                let favorites = controller.favorites.items.map(\.lastPathComponent)
                DebugSnapshot.log("  즐겨찾기: [\(favorites.joined(separator: ", "))]")
            }),
        ]
    }

    /// 아이콘·이름은 표가 끌기를 시작하고, 폴더 펼치기 버튼은 직접 클릭을 받는다.
    private func checkDragHitTargets(in list: FileListViewController) {
        let table = list.tableView
        guard let row = list.row(of: Self.sourceFolder.appendingPathComponent("폴더")),
              let cell = list.nameCell(atRow: row), let icon = cell.imageView, let name = cell.textField,
              let toggle = cell.subviews.first(where: { $0 is NSButton }), let content = table.window?.contentView else {
            return DebugSnapshot.log("  끌기 위치 검사 실패")
        }
        // 뒤 창에서 누를 때 AppKit이 묻는 두 가지: 첫 클릭을 받는지, 창을 앞으로 올리는 것을 뗄 때까지 미루는지.
        func hit(_ view: NSView) -> (view: NSView?, firstMouse: Bool, delays: Bool) {
            let point = view.convert(NSPoint(x: 4, y: view.bounds.midY), to: nil)
            guard let target = content.hitTest(content.superview?.convert(point, from: nil) ?? point),
                  let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                 windowNumber: table.window?.windowNumber ?? 0, context: nil,
                                                 eventNumber: 0, clickCount: 1, pressure: 1) else {
                return (nil, false, false)
            }
            return (target, target.acceptsFirstMouse(for: event), target.shouldDelayWindowOrdering(for: event))
        }
        for (label, view) in [("아이콘", icon), ("이름", name)] {
            let result = hit(view)
            DebugSnapshot.log("  \(label) 누름: 표가 받음 \(result.view === table), 첫 클릭 \(result.firstMouse), 창 순서 미룸 \(result.delays)")
        }
        DebugSnapshot.log("  펼치기 버튼 누름: 버튼이 받음 \(hit(toggle).view === toggle)")
        let item = FileIconItemView(frame: .zero)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        DebugSnapshot.log("  아이콘 보기 칸 누름: 첫 클릭 \(item.acceptsFirstMouse(for: down)), 창 순서 미룸 \(down.map(item.shouldDelayWindowOrdering) ?? false)")
    }

    /// 브라우저처럼 각 항목의 파일 URL을 직접 읽고, 앱에서 읽는 URL 목록과도 비교한다.
    private func checkDragExport(_ names: [String], from list: FileListViewController) {
        let table = list.tableView
        let rows = names.compactMap { list.row(of: Self.sourceFolder.appendingPathComponent($0)) }
        let writers = rows.compactMap { row in
            table.dataSource?.tableView?(table, pasteboardWriterForRow: row)
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        guard writers.count == names.count, board.writeObjects(writers) else {
            return DebugSnapshot.log("  파일 끌기 쓰기 실패: \(names)")
        }
        let items = board.pasteboardItems ?? []
        let paths = items.compactMap { $0.string(forType: .fileURL) }.compactMap { NSURL(string: $0)?.filePathURL?.path }
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        let filesOnly = items.allSatisfy { !$0.types.contains(.string) && !$0.types.contains(.URL) }
        let expected = rows.compactMap { list.item(at: $0)?.url.path }
        let matches = items.count == names.count && paths == expected && files?.map(\.path) == paths && filesOnly
        DebugSnapshot.log("  파일 끌기 \(names): \(matches ? "일치" : "불일치")")
    }

    // MARK: - 놓기

    private func info(_ names: [String], from index: Int, at location: NSPoint, mask: NSDragOperation, fromApp: Bool = true) -> DebugDraggingInfo {
        let browser = browser(index)
        let urls = names.map { browser.currentURL.appendingPathComponent($0) }
        let source: AnyObject? = fromApp ? browser.activeView.view : nil
        return DebugDraggingInfo(urls: urls, location: location, mask: mask, source: source, window: controller.window)
    }

    /// 목록에 놓기. `ontoRow`가 nil이면 빈 곳(행 사이), 아니면 그 이름의 행 위.
    private func listDrop(_ names: [String], from source: Int, to target: Int, ontoRow: String?, mask: NSDragOperation, fromApp: Bool = true) {
        let list = browser(target).listView
        let drag = info(names, from: source, at: .zero, mask: mask, fromApp: fromApp)
        let folder = browser(target).interactions.folderURL
        let row = ontoRow.flatMap { name in folder.flatMap { list.row(of: $0.appendingPathComponent(name)) } } ?? list.itemCount
        let dropOperation: NSTableView.DropOperation = ontoRow == nil ? .above : .on
        let operation = list.tableView(list.tableView, validateDrop: drag, proposedRow: row, proposedDropOperation: dropOperation)
        DebugSnapshot.log("  목록 검사: \(Self.describe(operation))")
        guard !operation.isEmpty else { return }
        let accepted = list.tableView(list.tableView, acceptDrop: drag, row: row, dropOperation: dropOperation)
        DebugSnapshot.log("  목록 받기: \(accepted)")
    }

    /// `tabBarIndex`번째 칸 탭 막대의 첫 탭 위에 놓기.
    private func tabDrop(_ names: [String], from source: Int, ontoTabBar tabBarIndex: Int) {
        let bars = Self.tabBars(in: controller.paneArea.view).sorted {
            $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX
        }
        guard bars.indices.contains(tabBarIndex), let tab = bars[tabBarIndex].itemViews.first else {
            DebugSnapshot.log("  탭 없음")
            return
        }
        let bar = bars[tabBarIndex]
        let location = tab.convert(NSPoint(x: tab.bounds.midX, y: tab.bounds.midY), to: nil)
        let drag = info(names, from: source, at: location, mask: FileDragSupport.sourceOperations)
        let operation = bar.draggingEntered(drag)
        DebugSnapshot.log("  탭 검사: \(Self.describe(operation)), 탭 강조: \(tab.isDropTarget)")
        guard !operation.isEmpty else { return }
        let accepted = bar.performDragOperation(drag)
        DebugSnapshot.log("  탭 받기: \(accepted), 탭 강조 남음: \(tab.isDropTarget)")
    }

    /// 사이드바에 놓기. `ontoFavorite`가 있으면 그 즐겨찾기 행 위, 없으면 즐겨찾기 끝(행 사이).
    private func sidebarDrop(_ names: [String], from source: Int, ontoFavorite folder: URL?) {
        let sidebar = controller.sidebar
        let drag = info(names, from: source, at: .zero, mask: FileDragSupport.sourceOperations)
        let item: Any?
        let index: Int
        if let folder {
            let key = folder.standardizedFileURL.path
            guard let row = sidebar.favoriteItems.first(where: { $0.pathKey == key }) else {
                DebugSnapshot.log("  즐겨찾기 행 없음")
                return
            }
            item = row
            index = NSOutlineViewDropOnItemIndex
        } else {
            item = sidebar.favoritesGroup
            index = sidebar.favoriteItems.count
        }
        let operation = sidebar.outlineView(sidebar.outlineView, validateDrop: drag, proposedItem: item, proposedChildIndex: index)
        DebugSnapshot.log("  사이드바 검사: \(Self.describe(operation))")
        guard !operation.isEmpty else { return }
        let accepted = sidebar.outlineView(sidebar.outlineView, acceptDrop: drag, item: item, childIndex: index)
        DebugSnapshot.log("  사이드바 받기: \(accepted)")
    }

    private static func tabBars(in view: NSView) -> [TabBarView] {
        (view as? TabBarView).map { [$0] } ?? view.subviews.flatMap { tabBars(in: $0) }
    }

    private static func describe(_ operation: NSDragOperation) -> String {
        if operation.isEmpty { return "받지 않음" }
        if operation.contains(.copy) { return "복사(+ 표시)" }
        if operation.contains(.move) { return "이동" }
        if operation.contains(.link) { return "가상본/즐겨찾기(링크)" }
        return "기타(\(operation.rawValue))"
    }
}

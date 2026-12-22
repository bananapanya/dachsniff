import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

// 아이콘·갤러리 보기: 실시간 갱신, 끌어 놓기, 키보드 선택, 확대, 이름 편집, 칸이 읽히는 방법.
extension BrowsingUITests {
    private func file(_ name: String, size: Int64? = nil, day: Double = 0) -> FileItem {
        FileItem(url: items([name])[0].url, name: name, isDirectory: false, size: size, modifiedAt: Date(timeIntervalSince1970: day * 86_400))
    }

    private func icons(_ items: [FileItem], _ settings: ViewSettings = ViewSettings(mode: .icon)) -> (IconViewController, NSWindow) {
        let icons = IconViewController(settings: settings, interactions: nil)
        let window = window(icons)
        icons.show(items, keepingState: false)
        icons.collectionView.layoutSubtreeIfNeeded()
        return (icons, window)
    }

    private func cell(_ url: URL, in icons: FileCollectionController) throws -> FileIconItemView {
        let path = try #require(icons.indexPath(for: url))
        return try #require(icons.collectionView.item(at: path)?.view as? FileIconItemView)
    }

    // MARK: - 실시간 갱신

    @Test func selectionFollowsTheFileWhenOrderChanges() {
        var settings = ViewSettings(mode: .icon)
        settings.setSort(.modified, ascending: false)
        let views = [IconViewController(settings: settings, interactions: nil), GalleryViewController(settings: settings, interactions: nil)]
        for view in views as [FileCollectionController] {
            let window = window(view)
            defer { window.close() }
            view.show([file("a", day: 3), file("b", day: 2), file("c", day: 1)], keepingState: false)
            view.select([file("b").url])
            // 다른 앱이 c를 고쳐 맨 앞으로 온다.
            view.show([file("a", day: 3), file("b", day: 2), file("c", day: 4)], keepingState: true)
            #expect(view.items.map(\.name) == ["c", "a", "b"])
            #expect(view.selectedItems.map(\.name) == ["b"])
            #expect(view.cursor.flatMap(view.item(at:))?.name == "b")
        }
    }

    @Test func fileMovingToAnotherGroupIsLaidOutAgain() {
        var settings = ViewSettings(mode: .icon)
        settings.grouping = .size
        settings.setSort(.name, ascending: true)
        let (icons, window) = icons([file("a", size: 5_000_000), file("b", size: 5_000), file("c", size: 5_000)], settings)
        defer { window.close() }
        icons.select([file("c").url])
        // b가 커져 앞 구간으로 간다. 이어 붙인 순서(a, b, c)는 그대로다.
        icons.show([file("a", size: 5_000_000), file("b", size: 5_000_000), file("c", size: 5_000)], keepingState: true)
        #expect(icons.sections.map { $0.items.map(\.name) } == [["a", "b"], ["c"]])
        #expect((0..<icons.collectionView.numberOfSections).map(icons.collectionView.numberOfItems(inSection:)) == [2, 1])
        #expect(icons.selectedItems.map(\.name) == ["c"])
    }

    /// 앞 목록의 키를 다시 써도 URL마다 제자리를 찾는다.
    @Test func placesStayRightThroughUpdates() {
        var generator = SystemRandomNumberGenerator()
        var settings = ViewSettings(mode: .icon)
        settings.setSort(.name, ascending: true)
        let (icons, window) = icons([], settings)
        defer { window.close() }
        var files: [FileItem] = []
        for round in 0..<60 {
            for _ in 0..<Int.random(in: 1...12, using: &generator) {
                let index = Int.random(in: 0...files.count, using: &generator)
                if index < files.count, Bool.random(using: &generator) {
                    files.remove(at: index)
                } else {
                    let number = Int.random(in: 0..<500, using: &generator), name = "사진 \(number).jpg"
                    guard !files.contains(where: { $0.name == name }) else { continue }
                    files.insert(file(name, size: Int64(number) * 40_000), at: index)
                }
            }
            if round % 10 == 9 {
                settings.grouping = settings.grouping == .none ? .size : .none
                icons.apply(settings)
            }
            icons.show(files, keepingState: round > 0)
            #expect(icons.itemCount == files.count)
            #expect(Set(icons.items.map(\.name)) == Set(files.map(\.name)))
            #expect(files.allSatisfy { file in icons.indexPath(for: file.url).flatMap(icons.item(at:))?.url == file.url })
        }
    }

    @Test func galleryFollowsChangesOfTheChosenFile() {
        let gallery = GalleryViewController(settings: ViewSettings(mode: .gallery), interactions: nil)
        gallery.usesQuickLook = false
        let window = window(gallery)
        defer { window.close() }
        let other = file("b.txt", size: 5_000)
        /// 큰 미리보기 아래에 `item`의 이름과 크기가 보이는지.
        func shows(_ item: FileItem) -> Bool {
            let texts = gallery.view.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
            return texts.contains(item.name) && texts.contains { $0.contains(FileItemFormatter().size(item)) }
        }
        let first = file("a.txt", size: 1_000)
        gallery.show([first, other], keepingState: false)
        #expect(shows(first))
        // 다른 앱이 고른 파일을 고친다.
        let edited = file("a.txt", size: 2_000)
        gallery.show([edited, other], keepingState: true)
        #expect(shows(edited))
        // 그 사이에 다른 파일도 생긴다.
        let again = file("a.txt", size: 3_000)
        gallery.show([again, file("aa.txt", size: 1), other], keepingState: true)
        #expect(shows(again))
    }

    // MARK: - 끌어 놓기

    @Test(arguments: [Grouping.none, .kind]) func iconViewTakesDropsEverywhere(_ grouping: Grouping) throws {
        let source = try temporaryFolder(["drag.txt"]), folder = try temporaryFolder(["file.txt"])
        defer {
            for url in [source, folder] { try? FileManager.default.removeItem(at: url) }
            DebugDraggingInfo.releasePasteboard()
        }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Sub"), withIntermediateDirectories: false)
        var settings = ViewSettings(mode: .icon)
        settings.grouping = grouping
        let (icons, window) = icons([], settings)
        defer { window.close() }
        var target: URL?, highlighted: [String] = []
        icons.interactions.folderURL = folder
        icons.interactions.onDropFiles = { _, folder, _ in target = folder }
        let view = icons.collectionView

        /// 놓은 폴더의 이름. 받지 않으면 nil.
        func drop(at point: NSPoint) -> String? {
            let info = DebugDraggingInfo(urls: [source.appendingPathComponent("drag.txt")], location: view.convert(point, to: nil),
                                         mask: [.copy, .move, .generic], source: nil, window: window)
            target = nil
            _ = view.draggingEntered(info)
            let operation = view.draggingUpdated(info)
            highlighted = view.visibleItems().filter { ($0.view as? FileIconItemView)?.isDropTarget == true }
                .compactMap { ($0 as? FileIconItem)?.file?.name }
            guard operation != [], view.prepareForDragOperation(info), view.performDragOperation(info) else { return nil }
            view.concludeDragOperation(info)
            return target?.lastPathComponent
        }
        let blank = NSPoint(x: view.visibleRect.maxX - 30, y: view.visibleRect.maxY - 30)
        #expect(drop(at: blank) == folder.lastPathComponent)

        icons.show(try DirectoryLoader().load(folder, includeHidden: false), keepingState: false)
        view.layoutSubtreeIfNeeded()
        #expect(drop(at: blank) == folder.lastPathComponent)
        #expect(highlighted.isEmpty)
        for (name, expected) in [("file.txt", folder.lastPathComponent), ("Sub", "Sub")] {
            let frame = try #require(icons.itemFrame(for: folder.appendingPathComponent(name)))
            #expect(drop(at: NSPoint(x: frame.midX, y: frame.midY)) == expected)
            #expect(highlighted == (name == "Sub" ? ["Sub"] : []))
        }
    }

    // MARK: - 선택과 확대

    @Test func shiftArrowBackShrinksTheSelection() {
        let (icons, window) = icons(items(["1", "2", "3", "4", "5"]))
        defer { window.close() }
        icons.select([icons.items[1].url])
        func extend(_ direction: GridDirection) -> String {
            _ = icons.moveSelection(direction, extending: true)
            return icons.selectedItems.map(\.name).joined()
        }
        #expect(extend(.right) == "23")
        #expect(extend(.right) == "234")
        #expect(extend(.left) == "23")
        #expect(extend(.left) == "2")
        // 시작한 항목을 지나면 반대쪽으로 늘어난다.
        #expect(extend(.left) == "12")
        #expect(extend(.left) == "12")
        #expect(extend(.right) == "2")
        // 다른 방법으로 고르면 거기서 새로 시작한다.
        icons.select([icons.items[3].url])
        #expect(extend(.left) == "34")
        _ = icons.moveSelection(.right, extending: false)
        #expect(icons.selectedItems.map(\.name) == ["4"])
    }

    @Test func zoomingKeepsWhatIsInView() throws {
        let (icons, window) = icons(items((1000..<1800).map(String.init)))
        defer { window.close() }
        func resize(_ size: Double) {
            var settings = icons.viewSettings
            settings.iconSize = size
            icons.apply(settings)
        }
        let view = icons.collectionView, sizes = stride(from: 68.0, through: 128, by: 4)
        func center() -> NSPoint { NSPoint(x: view.visibleRect.midX, y: view.visibleRect.midY) }
        view.scroll(NSPoint(x: 0, y: 6_000))
        let middle = try #require(icons.item(at: center()) ?? icons.item(at: NSPoint(x: center().x, y: center().y + 20))).url
        for size in sizes { resize(size) }
        let zoomed = try #require(icons.itemFrame(for: middle))
        #expect(abs(zoomed.midY - center().y) < zoomed.height)
        for size in sizes.reversed() { resize(size) }
        let restored = try #require(icons.itemFrame(for: middle))
        #expect(abs(restored.midY - center().y) < restored.height)

        // 보이던 선택 항목은 화면 끝에 있어도 계속 보인다.
        let edge = try #require(icons.item(at: NSPoint(x: 60, y: view.visibleRect.maxY - 60))).url
        icons.select([edge])
        for size in sizes { resize(size) }
        #expect(view.visibleRect.contains(try #require(icons.itemFrame(for: edge))))

        view.scroll(.zero)
        resize(64)
        #expect(view.visibleRect.minY == 0)
    }

    // MARK: - 이름 편집

    @Test func renameFieldFollowsItsCell() throws {
        let folder = try temporaryFolder((0..<8).map { "file\($0).txt" })
        defer { try? FileManager.default.removeItem(at: folder) }
        let (icons, window) = icons(try DirectoryLoader().load(folder, includeHidden: false))
        defer { window.close() }
        let url = folder.appendingPathComponent("file2.txt")
        #expect(icons.beginRenaming(url))
        let field = try #require(icons.interactions.renameController.activeField)
        let editor = try #require(field.currentEditor())
        editor.insertText("half")
        func expectFieldOnItsCell(_ change: String) throws {
            let label = try #require(icons.labelFrame(for: url))
            #expect(abs(field.frame.midX - label.midX) <= 1 && field.frame.contains(NSPoint(x: label.midX, y: label.midY)), "\(change)")
            #expect(field.currentEditor() === editor && editor.string == "half.txt" && editor.selectedRange.location == 4, "\(change)")
        }
        try expectFieldOnItsCell("시작")
        var settings = icons.viewSettings
        settings.iconSize = 128
        settings.textSize = 15
        icons.apply(settings)
        try expectFieldOnItsCell("크기")
        #expect(field.font?.pointSize == 15)
        settings.setSort(.name, ascending: false)
        icons.apply(settings)
        try expectFieldOnItsCell("정렬")
        window.setContentSize(NSSize(width: 420, height: 600))
        window.layoutIfNeeded()
        try expectFieldOnItsCell("창 너비")
        icons.interactions.renameController.cancel()
        #expect(!icons.isRenaming && field.superview == nil)
    }

    // MARK: - 읽히는 방법

    @Test func voiceOverReadsTheNameOfEachItem() throws {
        let (icons, window) = icons(items(["사진.jpg", "문서.txt"]))
        defer { window.close() }
        icons.select([items(["사진.jpg"])[0].url])
        for (name, isSelected) in [("사진.jpg", true), ("문서.txt", false)] {
            let cell = try cell(items([name])[0].url, in: icons)
            let read = NSAccessibility.unignoredChildren(from: cell.accessibilityChildren() ?? [])
            let image = try #require(read.first as? NSCell)
            #expect(read.count == 1 && image.accessibilityRole() == .image)
            #expect(image.accessibilityLabel() == name)
            #expect(image.isAccessibilitySelected() == isSelected)
        }
    }

    @Test func toolTipTellsWhatTheCellCannotShow() throws {
        let short = items(["짧은 이름.txt"])[0], long = items([String(repeating: "아주 긴 이름 ", count: 12) + ".txt"])[0]
        let (icons, window) = icons([short, long])
        defer { window.close() }
        #expect(try cell(short.url, in: icons).toolTip == nil)
        #expect(try cell(long.url, in: icons).toolTip == long.name)
        icons.showsItemLocations = true
        icons.refreshVisibleItems(fully: true)
        #expect(try cell(short.url, in: icons).toolTip == "/tmp/dachsniff-ui")
        #expect(try cell(long.url, in: icons).toolTip == "/tmp/dachsniff-ui")
    }
}

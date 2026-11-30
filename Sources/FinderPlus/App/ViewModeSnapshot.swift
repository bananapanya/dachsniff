import AppKit
import FinderPlusCore

/// 아이콘·갤러리 보기를 창 하나에 띄워 찍는 개발용 스냅샷. 보기 방식 전환이 통합되기 전까지 쓴다.
///
/// `FINDERPLUS_SNAPSHOT`과 함께 `FINDERPLUS_VIEW_SNAPSHOT`을 주면 일반 창 대신 이 화면을 찍는다.
/// 임시 폴더에 여러 종류의 파일(직접 만든 그림, 글, 폴더, 한글 이름, 숨김 파일)을 만들어 보여 준다.
/// 쓰려면 `AppDelegate`의 스냅샷 분기에서 외관을 정한 직후에
/// `if ViewModeSnapshot.runIfRequested(output: snapshotURL) { return }`를 부른다(통합 전이라 연결은 커밋하지 않았다).
///
/// | 값 | 내용 |
/// |---|---|
/// | `icon` | 아이콘 64, 글자 12, 두 항목 선택, 한 항목 잘라냄 |
/// | `icon-large` | 아이콘 160, 글자 13 |
/// | `icon-small` | 아이콘 32, 글자 11 |
/// | `icon-grouped` | 종류별 그룹, 아이콘 48 |
/// | `gallery` | 갤러리(그림 선택). `FINDERPLUS_VIEW_SNAPSHOT_QL=0`이면 Quick Look 없이 |
/// | `keys` | 키 입력·조회 API를 흉내 내 결과를 표준 오류에 적는다 |
/// | `mouse` | ⌘/⇧클릭·더블클릭·우클릭 대상을 흉내 내 결과를 적는다 |
/// | `big` | 가짜 항목 3만 개를 보여 주고 걸린 시간을 적는다 |
enum ViewModeSnapshot {
    private static let environment = ProcessInfo.processInfo.environment
    private static var window: NSWindow?

    /// 요청됐으면 화면을 띄우고 찍을 일정을 잡은 뒤 true.
    static func runIfRequested(output: URL) -> Bool {
        guard let scenario = environment["FINDERPLUS_VIEW_SNAPSHOT"] else { return false }
        let folder = SnapshotFixture.makeFolder()
        let items = (try? DirectoryLoader().load(folder, includeHidden: true)) ?? []
        let controller: FileCollectionController
        var settings = ViewSettings(mode: .icon)
        var log: [String] = []

        switch scenario {
        case "gallery":
            let gallery = GalleryViewController(settings: ViewSettings(mode: .gallery))
            gallery.usesQuickLook = environment["FINDERPLUS_VIEW_SNAPSHOT_QL"] != "0"
            controller = gallery
        case "icon-large":
            settings.iconSize = 160
            settings.textSize = 13
            controller = IconViewController(settings: settings)
        case "icon-small":
            settings.iconSize = 32
            settings.textSize = 11
            controller = IconViewController(settings: settings)
        case "icon-grouped":
            settings.iconSize = 48
            settings.grouping = .kind
            controller = IconViewController(settings: settings)
        default:
            controller = IconViewController(settings: settings)
        }

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
                              styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
        window.title = "보기 스냅샷: \(scenario)"
        window.contentViewController = controller
        window.setContentSize(NSSize(width: 760, height: 520))
        window.orderBack(nil)
        self.window = window
        controller.onOpen = { log.append("열기: " + $0.map(\.name).joined(separator: ", ")) }
        controller.onBack = { log.append("뒤로") }
        controller.onOpenInNewTab = { log.append("새 탭에서 열기: " + $0.map(\.name).joined(separator: ", ")) }

        if scenario == "big" {
            log.append(contentsOf: SnapshotFixture.showMany(in: controller))
        } else {
            controller.show(items)
        }
        controller.focus()
        window.makeKey()

        switch scenario {
        case "gallery":
            if let image = items.first(where: { $0.name == "풍경.png" }) { controller.select(image.url) }
        case "keys":
            log.append(contentsOf: SnapshotFixture.exerciseKeys(on: controller, items: items))
        case "mouse":
            log.append(contentsOf: SnapshotFixture.exerciseMouse(on: controller, items: items))
        case "big":
            break
        default:
            selectSample(in: controller, items: items)
        }

        let delay = environment["FINDERPLUS_SNAPSHOT_DELAY"].flatMap(TimeInterval.init) ?? 2.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            log.append("항목 \(controller.itemCount)개, 선택: " + controller.selectedItems.map(\.name).joined(separator: ", "))
            log.append("key 창: \(window.isKeyWindow), 강조: \(controller.collectionView.isEmphasized)")
            FileHandle.standardError.write(Data((log.joined(separator: "\n") + "\n").utf8))
            let written = write(window, to: output)
            try? FileManager.default.removeItem(at: folder)
            exit(written ? 0 : 1)
        }
        return true
    }

    /// 두 항목을 고르고(하나는 긴 이름), 한 항목을 잘라낸 것으로 표시한다.
    private static func selectSample(in controller: FileCollectionController, items: [FileItem]) {
        let picks = items.filter { $0.name.hasPrefix("아주 긴") || $0.name == "풍경.png" }
        let paths = Set(picks.compactMap { controller.indexPath(for: $0.url) })
        controller.setSelection(paths, cursor: paths.first, scroll: false)
        if let cut = items.first(where: { $0.name == "README.md" }) {
            controller.cutURLs = [cut.url]
        }
    }

    private static func write(_ window: NSWindow, to url: URL) -> Bool {
        guard let view = window.contentView else { return false }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }
}

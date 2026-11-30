import AppKit
import FinderPlusCore

/// `ViewModeSnapshot`이 쓰는 임시 폴더와 흉내 낸 입력(개발용).
enum SnapshotFixture {
    /// 여러 종류의 파일을 담은 임시 폴더를 만든다. 부른 쪽이 지운다.
    static func makeFolder() -> URL {
        let manager = FileManager.default
        let root = manager.temporaryDirectory
            .appendingPathComponent("finderplus-views-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? manager.removeItem(at: root)
        try? manager.createDirectory(at: root, withIntermediateDirectories: true)

        for folder in ["사진", "Documents", "빈 폴더"] {
            try? manager.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        let texts = [
            "메모.txt": "장보기\n- 사과\n- 우유\n- 달걀\n\n다음 주 회의 준비하기",
            "README.md": "# FinderPlus\n\nFinder 대체를 목표로 하는 macOS 파일 매니저.\n\n## 보기\n- 아이콘\n- 갤러리\n",
            "main.swift": "import AppKit\n\nlet app = NSApplication.shared\napp.run()\n",
            "아주 긴 한국어 파일 이름은 두 줄에 다 들어가지 않으면 가운데가 생략됩니다.txt": "긴 이름 확인용",
            ".hidden-config": "secret=1\n",
        ]
        for (name, text) in texts {
            try? text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        write(image(width: 800, height: 500, draw: drawLandscape), to: root.appendingPathComponent("풍경.png"), type: .png)
        write(image(width: 400, height: 700, draw: drawPortrait), to: root.appendingPathComponent("portrait.jpg"), type: .jpeg)
        write(image(width: 512, height: 512, draw: drawRings), to: root.appendingPathComponent("square.png"), type: .png)
        writePDF(to: root.appendingPathComponent("a-really-long-file-name-without-any-spaces-that-must-break.pdf"))
        return root
    }

    /// 가짜 항목 3만 개를 보여 주고 걸린 시간을 돌려준다.
    static func showMany(in controller: FileCollectionController) -> [String] {
        let kinds = ["텍스트 문서", "PNG 이미지", "폴더", "PDF 문서"]
        let items = (0..<30_000).map { index in
            FileItem(url: URL(fileURLWithPath: "/private/var/empty/finderplus-fake/파일 \(index).txt"),
                     name: "파일 \(index).txt", isDirectory: false, size: Int64(index * 10),
                     modifiedAt: Date(timeIntervalSince1970: Double(index) * 3600), kind: kinds[index % kinds.count])
        }
        var log: [String] = []
        let start = Date()
        controller.show(items)
        controller.collectionView.layoutSubtreeIfNeeded()
        log.append(String(format: "3만 개 show+배치: %.0fms", Date().timeIntervalSince(start) * 1000))
        let scrollStart = Date()
        controller.select(items[15_000].url)
        controller.collectionView.layoutSubtreeIfNeeded()
        log.append(String(format: "가운데 선택+스크롤: %.0fms, 보이는 칸 %d개", Date().timeIntervalSince(scrollStart) * 1000,
                          controller.collectionView.visibleItems().count))
        var settings = controller.viewSettings
        settings.grouping = .kind
        let groupStart = Date()
        controller.apply(settings)
        controller.collectionView.layoutSubtreeIfNeeded()
        log.append(String(format: "종류별 그룹으로 바꾸기: %.0fms, 선택 유지: %@", Date().timeIntervalSince(groupStart) * 1000,
                          controller.selectedItems.map(\.name).joined()))
        return log
    }

    /// 키 입력과 조회 API를 흉내 내 결과를 적는다.
    static func exerciseKeys(on controller: FileCollectionController, items: [FileItem]) -> [String] {
        let view = controller.collectionView
        view.layoutSubtreeIfNeeded()
        var log: [String] = []
        func selection() -> String { controller.selectedItems.map(\.name).joined(separator: ", ") }
        func press(_ label: String, _ keyCode: UInt16, _ characters: String = "", _ flags: NSEvent.ModifierFlags = []) {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                               windowNumber: view.window?.windowNumber ?? 0, context: nil,
                                               characters: characters, charactersIgnoringModifiers: characters,
                                               isARepeat: false, keyCode: keyCode) else { return }
            view.keyDown(with: event)
            log.append("\(label) → \(selection())")
        }
        press("→(선택 없음)", 124)
        press("→", 124)
        press("↓", 125)
        press("⇧→", 124, "", .shift)
        press("← (⇧ 해제)", 123)
        press("type '메'", 0, "메")
        controller.typeSelectBuffer.reset()
        press("type 'r'(새 검색)", 15, "r")
        press("Return", 36, "\r")
        press("Delete", 51, "\u{7f}")

        if let readme = items.first(where: { $0.name == "README.md" }),
           let frame = controller.itemFrame(for: readme.url), let label = controller.labelFrame(for: readme.url) {
            let hit = controller.item(at: NSPoint(x: frame.midX, y: frame.midY))?.name ?? "없음"
            log.append("README 칸 \(NSStringFromRect(frame)), 이름 \(NSStringFromRect(label)), 칸 가운데 항목: \(hit)")
            log.append("빈 곳 항목: \(controller.item(at: NSPoint(x: 2, y: 2))?.name ?? "없음")")
        }
        log.append("actionItems(메뉴 없음): " + controller.actionItems.map(\.name).joined(separator: ", "))
        var settings = controller.viewSettings
        settings.setSort(.size, ascending: false)
        controller.apply(settings)
        log.append("크기 내림차순 뒤 선택: \(selection()), 첫 항목: \(controller.item(at: IndexPath(item: 0, section: 0))?.name ?? "")")
        settings.grouping = .kind
        controller.apply(settings)
        log.append("종류별 그룹: 구간 \(controller.sections.map(\.title)), 선택: \(selection())")
        return log
    }

    /// 마우스 입력을 흉내 낸다. 놓기(mouseUp)를 대기열에 넣고 누르기를 컬렉션 뷰에 보낸다.
    /// 수식 키 없는 클릭과 고무줄 선택은 컬렉션 뷰가 실제 버튼 상태를 보므로 이렇게는 확인할 수 없다(⌘·⇧클릭, 더블클릭, 우클릭만).
    static func exerciseMouse(on controller: FileCollectionController, items: [FileItem]) -> [String] {
        let view = controller.collectionView
        view.layoutSubtreeIfNeeded()
        var log: [String] = []
        func center(_ name: String) -> NSPoint {
            guard let url = items.first(where: { $0.name == name })?.url, let frame = controller.itemFrame(for: url) else { return .zero }
            return NSPoint(x: frame.midX, y: frame.midY)
        }
        func event(_ type: NSEvent.EventType, _ point: NSPoint, clicks: Int, flags: NSEvent.ModifierFlags) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: flags,
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: view.window?.windowNumber ?? 0,
                               context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)
        }
        func click(_ label: String, _ point: NSPoint, clicks: Int = 1, flags: NSEvent.ModifierFlags = []) {
            guard let down = event(.leftMouseDown, point, clicks: clicks, flags: flags) else { return }
            if let up = event(.leftMouseUp, point, clicks: clicks, flags: flags) { NSApp.postEvent(up, atStart: false) }
            view.mouseDown(with: down)
            log.append("\(label) → " + controller.selectedItems.map(\.name).joined(separator: ", "))
        }
        click("⌘클릭 메모.txt", center("메모.txt"), flags: .command)
        click("⌘클릭 main.swift", center("main.swift"), flags: .command)
        click("⇧클릭 square.png", center("square.png"), flags: .shift)
        click("더블클릭 portrait.jpg", center("portrait.jpg"), clicks: 2)
        click("⌘더블클릭 Documents", center("Documents"), clicks: 2, flags: .command)
        for name in ["square.png", "portrait.jpg"] {
            guard let right = event(.rightMouseDown, center(name), clicks: 1, flags: []) else { continue }
            _ = view.menu(for: right)
            log.append("\(name) 우클릭 뒤 actionItems: " + controller.actionItems.map(\.name).joined(separator: ", "))
        }
        return log
    }

    // MARK: - 그림 만들기

    private static func image(width: Int, height: Int, draw: (CGContext, CGFloat, CGFloat) -> Void) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(context, CGFloat(width), CGFloat(height))
        return context.makeImage()
    }

    private static func drawLandscape(_ context: CGContext, _ width: CGFloat, _ height: CGFloat) {
        let colors = [CGColor(red: 0.35, green: 0.6, blue: 0.95, alpha: 1), CGColor(red: 0.95, green: 0.8, blue: 0.6, alpha: 1)]
        if let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: .zero, options: [])
        }
        context.setFillColor(CGColor(red: 1, green: 0.85, blue: 0.3, alpha: 1))
        context.fillEllipse(in: CGRect(x: width * 0.7, y: height * 0.55, width: 110, height: 110))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height * 0.3))
    }

    private static func drawPortrait(_ context: CGContext, _ width: CGFloat, _ height: CGFloat) {
        context.setFillColor(CGColor(red: 0.15, green: 0.12, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.95, green: 0.4, blue: 0.5, alpha: 1))
        context.fillEllipse(in: CGRect(x: width * 0.2, y: height * 0.35, width: width * 0.6, height: width * 0.6))
    }

    private static func drawRings(_ context: CGContext, _ width: CGFloat, _ height: CGFloat) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for ring in 0..<6 {
            let inset = CGFloat(ring) * 40
            context.setFillColor(CGColor(red: CGFloat(ring) / 6, green: 0.4, blue: 1 - CGFloat(ring) / 6, alpha: 1))
            context.fillEllipse(in: CGRect(x: inset, y: inset, width: width - inset * 2, height: height - inset * 2))
        }
    }

    private static func write(_ image: CGImage?, to url: URL, type: NSBitmapImageRep.FileType) {
        guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: type, properties: [:]) else { return }
        try? data.write(to: url)
    }

    private static func writePDF(to url: URL) {
        var box = CGRect(x: 0, y: 0, width: 300, height: 400)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 30, y: 300, width: 240, height: 60))
        context.setFillColor(CGColor(gray: 0.6, alpha: 1))
        for line in 0..<8 {
            context.fill(CGRect(x: 30, y: 260 - line * 26, width: line % 3 == 2 ? 150 : 240, height: 10))
        }
        context.endPDFPage()
        context.closePDF()
    }
}

import AppKit
import DachsniffCore

/// 5단계 보기 부품(컬럼 보기, 미리보기 패널, 보기 옵션, 경로 자동완성)을 탐색 창에 붙이기 전에 따로 찍는 스냅샷.
///
/// `DACHSNIFF_SNAPSHOT=/tmp/s5.png DACHSNIFF_SNAPSHOT_SCENARIO=stage5-views`로 실행하면 임시 폴더 트리를 만들고
/// `s5-columns.png`, `s5-preview.png`, `s5-options.png`, `s5-completion.png`, `s5-conflict.png`를 저장한 뒤 트리를 지우고 종료한다.
/// `DACHSNIFF_SNAPSHOT_APPEARANCE`, `DACHSNIFF_SNAPSHOT_DELAY`(기본 2.5초)를 따른다.
///
/// 앱 시작 코드에서 스냅샷 분기 맨 앞에 `if DebugComponentSnapshot.runIfRequested() { return }`를 불러야 동작한다.
enum DebugComponentSnapshot {
    static let scenarioName = "stage5-views"
    private static var runner: Stage5SnapshotRunner?

    /// 스냅샷 모드이고 시나리오가 `stage5-views`면 실행하고 true.
    static func runIfRequested() -> Bool {
        let environment = ProcessInfo.processInfo.environment
        guard let output = DebugSnapshot.outputURL, environment["DACHSNIFF_SNAPSHOT_SCENARIO"] == scenarioName else {
            return false
        }
        let delay = environment["DACHSNIFF_SNAPSHOT_DELAY"].flatMap(TimeInterval.init) ?? 2.5
        do {
            let runner = try Stage5SnapshotRunner(output: output, delay: delay)
            self.runner = runner
            runner.start()
        } catch {
            FileHandle.standardError.write(Data("임시 트리를 만들 수 없습니다: \(error)\n".utf8))
            exit(1)
        }
        return true
    }
}

private final class Stage5SnapshotRunner {
    private let output: URL
    private let delay: TimeInterval
    private let fixture: DebugSnapshotFixture
    private var windows: [NSWindow] = []
    private let columns = ColumnViewController()
    private var previews: [PreviewPaneViewController] = []
    private var optionPanels: [ViewOptionsPanelController] = []
    private let pathField = NSTextField()
    private lazy var completion = PathCompletionController(textField: pathField)
    private var log: [String] = []

    init(output: URL, delay: TimeInterval) throws {
        self.output = output
        self.delay = delay
        fixture = try DebugSnapshotFixture.make()
    }

    func start() {
        showColumns()
        showPreviews()
        showOptions()
        showCompletion()
        after(0.8) { [self] in
            columns.select(fixture.cover)
            columns.focus()
            _ = completion.handleCommand(#selector(NSResponder.moveDown(_:)))
            _ = completion.handleCommand(#selector(NSResponder.moveDown(_:)))
        }
        after(delay) { [self] in
            capture()
            checkCompletionKeys()
        }
    }

    // MARK: - 장면

    private func showColumns() {
        columns.onColumnPathChange = { [weak self] url in self?.log.append("onColumnPathChange: \(url.path)") }
        let window = makeWindow(columns, size: NSSize(width: 1240, height: 520), title: "컬럼 보기")
        columns.showPath(fixture.design, root: fixture.root)
        windows.append(window)
    }

    private func showPreviews() {
        let photos = ["바다", "산", "도시"].map { fixture.root.appendingPathComponent("사진/\($0).png") }
        let cases: [([URL], URL)] = [
            ([fixture.cover], fixture.design),
            ([fixture.minutes], fixture.project),
            (photos + [fixture.design], fixture.root),
            ([], fixture.project),
        ]
        let row = NSStackView()
        row.spacing = 1
        for (urls, folder) in cases {
            let preview = PreviewPaneViewController()
            preview.view.widthAnchor.constraint(equalToConstant: PreviewPaneViewController.preferredWidth).isActive = true
            row.addArrangedSubview(preview.view)
            preview.show(urls.compactMap(DirectoryLoader().item(at:)), folder: folder)
            previews.append(preview)
        }
        let container = NSViewController()
        container.view = row
        windows.append(makeWindow(container, size: NSSize(width: 4 * 281, height: 640), title: "미리보기 패널"))
    }

    private func showOptions() {
        var list = ViewSettings(mode: .list, grouping: .kind)
        list.listColumns.toggle(.created)
        list.setSort(.modified, ascending: false)
        let icon = ViewSettings(mode: .icon, iconSize: 96, textSize: 13, showsPreview: true)
        let column = ViewSettings(mode: .column, showsPreview: true)
        for settings in [list, icon, column] {
            let panel = ViewOptionsPanelController(settings: settings)
            panel.show(for: fixture.project, settings: settings)
            optionPanels.append(panel)
        }
    }

    private func showCompletion() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 300))
        pathField.frame = NSRect(x: 16, y: 300 - 16 - 24, width: 608, height: 24)
        pathField.autoresizingMask = [.width, .minYMargin]
        pathField.usesSingleLineMode = true
        container.addSubview(pathField)
        let controller = NSViewController()
        controller.view = container
        let window = makeWindow(controller, size: container.frame.size, title: "경로 자동완성")
        windows.append(window)

        window.makeFirstResponder(pathField)
        let text = fixture.root.path + "/D"
        (pathField.currentEditor() as? NSTextView)?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        completion.textDidChange()
    }

    private func makeWindow(_ controller: NSViewController, size: NSSize, title: String) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: 60 + 40 * windows.count, y: 120), size: size),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        window.setContentSize(size)
        window.orderFront(nil)
        return window
    }

    // MARK: - 찍기

    private func capture() {
        log.append("컬럼: " + columns.columnDirectories.map(\.lastPathComponent).joined(separator: " > "))
        log.append("현재 폴더: \(columns.columnPath?.lastPathComponent ?? "-"), 항목 \(columns.itemCount)개, 선택 "
                   + columns.selectedItems.map(\.name).joined(separator: ", "))
        log.append("자동완성 후보: " + completion.state.candidates.map(\.name).joined(separator: ", ")
                   + " / 강조 \(completion.state.highlightedIndex.map(String.init) ?? "-")")

        save(render([windows[0].contentView]), "columns")
        save(render([windows[1].contentView]), "preview")
        save(render(optionPanels.compactMap { $0.window?.contentView?.superview }), "options")
        save(renderCompletion(), "completion")
        captureConflict()
    }

    /// 실제 충돌을 만들거나 응답을 받지 않고 비교 화면과 표준 단추의 배치를 확인한다.
    private func captureConflict() {
        let date = Date(timeIntervalSince1970: 1_797_200_000)
        let model = ConflictPromptModel(
            kind: .copy,
            source: .init(url: fixture.cover, isDirectory: false, size: 850_000, modified: date),
            existing: .init(url: fixture.project.appendingPathComponent(fixture.cover.lastPathComponent),
                            isDirectory: false, size: 2_300_000, modified: date.addingTimeInterval(-86400)),
            canMerge: false, canReplace: true)
        let (alert, _) = ConflictDialogPresenter.makeAlert(for: model)
        alert.layout()
        save(render([alert.window.contentView?.superview]), "conflict")
    }

    /// 자동완성 키 동작을 실제 필드 편집기로 확인한다. 강조 후보에서 Tab, 새로 입력한 뒤 ↓ → Esc → ↓ → Return.
    private func checkCompletionKeys() {
        _ = completion.handleCommand(#selector(NSResponder.insertTab(_:)))
        log.append("Tab 뒤 입력: \(relative(editorText))")
        replaceEditorText(fixture.documents.path + "/")
        after(0.6) { [self] in
            log.append("'문서/' 후보: " + completion.state.candidates.map(\.name).joined(separator: ", "))
            _ = completion.handleCommand(#selector(NSResponder.moveDown(_:)))
            let escHandled = completion.handleCommand(#selector(NSResponder.cancelOperation(_:)))
            log.append("열린 목록에서 Esc 소비: \(escHandled), 목록 \(completion.popup.isVisible ? "열림" : "닫힘")")
            _ = completion.handleCommand(#selector(NSResponder.moveDown(_:)))
            let returnHandled = completion.handleCommand(#selector(NSResponder.insertNewline(_:)))
            log.append("Return 소비: \(returnHandled), 필드 값(stringValue): \(relative(pathField.stringValue)), 목록 "
                       + (completion.popup.isVisible ? "열림" : "닫힘"))
            log.append("닫힌 뒤 Esc 소비: \(completion.handleCommand(#selector(NSResponder.cancelOperation(_:))))")
            FileHandle.standardError.write(Data((log.joined(separator: "\n") + "\n").utf8))
            fixture.remove()
            exit(0)
        }
    }

    private func replaceEditorText(_ text: String) {
        guard let editor = pathField.currentEditor() as? NSTextView else { return }
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
        completion.textDidChange()
    }

    private func relative(_ path: String) -> String {
        path.replacingOccurrences(of: fixture.root.path, with: "<root>")
    }

    private var editorText: String {
        (pathField.currentEditor() as? NSTextView)?.string ?? pathField.stringValue
    }

    private func renderCompletion() -> NSImage? {
        // 창 테두리 뷰(제목 막대와 창 배경 포함)를 찍는다. 내용 뷰만 찍으면 투명한 곳이 흰색으로 남는다.
        guard let window = windows.last, let content = window.contentView?.superview,
              let base = bitmap(content) else { return nil }
        let contentRect = window.frame
        let popupWindow = completion.popup.window
        guard popupWindow.isVisible, let popupContent = popupWindow.contentView, let popup = bitmap(popupContent) else {
            return image(base, size: content.bounds.size)
        }
        let union = contentRect.union(popupWindow.frame)
        return paint(union.size) {
            resolved(.windowBackgroundColor).setFill()
            NSRect(origin: .zero, size: union.size).fill()
            base.draw(in: contentRect.offsetBy(dx: -union.minX, dy: -union.minY))
            // 창 서버가 섞는 메뉴 배경(vibrancy)은 캐시에 그려지지 않아 비슷한 색을 먼저 깐다.
            let popupRect = popupWindow.frame.offsetBy(dx: -union.minX, dy: -union.minY)
            let radius = PathCompletionPopup.cornerRadius
            let shape = NSBezierPath(roundedRect: popupRect, xRadius: radius, yRadius: radius)
            resolved(Theme.surface).setFill()
            shape.fill()
            shape.addClip()
            popup.draw(in: popupRect)
        }
    }

    /// 뷰들을 가로로 이어 붙인 그림.
    private func render(_ views: [NSView?]) -> NSImage? {
        let parts = views.compactMap { view in view.flatMap { view in bitmap(view).map { ($0, view.bounds.size) } } }
        guard !parts.isEmpty else { return nil }
        let gap: CGFloat = 12
        let size = NSSize(width: parts.reduce(0) { $0 + $1.1.width } + gap * CGFloat(parts.count - 1),
                          height: parts.map(\.1.height).max() ?? 0)
        return paint(size) {
            resolved(.windowBackgroundColor).setFill()
            NSRect(origin: .zero, size: size).fill()
            var x: CGFloat = 0
            for (rep, partSize) in parts {
                let frame = NSRect(x: x, y: size.height - partSize.height, width: partSize.width, height: partSize.height)
                rep.draw(in: frame, from: NSRect(origin: .zero, size: rep.size), operation: .sourceOver,
                         fraction: 1, respectFlipped: false, hints: nil)
                x += partSize.width + gap
            }
        }
    }

    /// 창 배경은 내용 뷰 캐시에 들어가지 않아 직접 깐다.
    private func paint(_ size: NSSize, _ body: () -> Void) -> NSImage {
        let canvas = NSImage(size: size)
        canvas.lockFocus()
        body()
        canvas.unlockFocus()
        return canvas
    }

    /// 시스템 색을 앱 외관(스냅샷의 밝게/어둡게) 기준의 고정 색으로 바꾼다. 이미지에 그릴 때는 외관이 따라오지 않는다.
    private func resolved(_ color: NSColor) -> NSColor {
        var result = color
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB) ?? color
        }
        return result
    }

    private func bitmap(_ view: NSView) -> NSBitmapImageRep? {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private func image(_ rep: NSBitmapImageRep, size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private func save(_ image: NSImage?, _ suffix: String) {
        let target = URL(fileURLWithPath: output.deletingPathExtension().path + "-\(suffix).png")
        guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let data = rep.representation(using: .png, properties: [:]), (try? data.write(to: target)) != nil else {
            log.append("저장 실패: \(target.path)")
            return
        }
        log.append("저장: \(target.path)")
    }

    private func after(_ seconds: TimeInterval, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: action)
    }
}

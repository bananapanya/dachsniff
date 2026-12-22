import AppKit
import DachsniffCore

// MARK: - 그 자리 이름 변경
//
// 아이콘 보기: 칸의 이름 자리(`labelFrame`)에 입력란을 얹어 고친다. 갤러리: 큰 미리보기 아래 이름을 고친다.
// 편집과 검사는 칸의 `interactions.renameController`가 한다(목록·컬럼과 같다). 편집하는 동안 받은 목록은 끝난 뒤 반영한다.

extension FileCollectionController {
    var isRenaming: Bool { interactions.isRenaming }

    /// `url` 항목을 골라 보이게 하고 이름 편집을 시작한다. 화면에 없으면 false.
    @discardableResult
    func beginRenaming(_ url: URL) -> Bool {
        guard !isRenaming, let path = indexPath(for: url), let file = item(at: path) else { return false }
        setSelection([path], cursor: path, scroll: true)
        guard let field = renameField(for: file) else { return false }
        let started = interactions.beginRenaming(
            file, in: field,
            provider: { [weak self] item in self?.renameField(for: item) },
            onEnd: { [weak self] in self?.renamingDidEnd() })
        if !started { renameFieldDidEnd() }
        return started
    }

    /// 크기·정렬·창 너비가 바뀌어 칸이 옮겨 가면 입력란도 따라간다. 입력하던 글자는 그대로 둔다.
    func moveRenameField() {
        guard renameField != nil, let file = interactions.renameController.item else { return }
        overlayRenameField(for: file)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        moveRenameField()
    }

    /// 칸 이름 자리에 얹는 입력란. 이름을 그리지 않는 칸(필름 띠)이면 nil.
    @discardableResult
    func overlayRenameField(for file: FileItem) -> NSTextField? {
        guard let label = labelFrame(for: file.url) else { return nil }
        let style = itemStyle
        let field = renameField ?? Self.makeOverlayField()
        field.font = style.font
        // 이름(두 줄일 수 있다)을 다 덮고, 칸보다 조금 넓게 둔다. 긴 이름은 입력란 안에서 옆으로 흐른다.
        let cellWidth = itemFrame(for: file.url)?.width ?? label.width
        let width = max(label.width + 16, cellWidth + 8)
        let height = max(label.height, ceil(style.lineHeight)) + 6
        field.frame = NSRect(x: label.midX - width / 2, y: label.minY - 3, width: width, height: height).integral
        if field.superview !== collectionView {
            collectionView.addSubview(field, positioned: .above, relativeTo: nil)
        }
        renameField = field
        return field
    }

    func removeOverlayRenameField() {
        renameField?.removeFromSuperview()
        renameField = nil
    }

    private static func makeOverlayField() -> NSTextField {
        let field = NSTextField(labelWithString: "")
        field.alignment = .center
        field.isBordered = true
        field.bezelStyle = .squareBezel
        field.usesSingleLineMode = true
        return field
    }

    private func renamingDidEnd() {
        defer { filterBar?.resumeAfterRename() }
        renameFieldDidEnd()
        if let deferred = deferredShow {
            deferredShow = nil
            show(deferred.items, keepingState: deferred.keepingState)
        }
        if view.window?.firstResponder !== collectionView {
            focus()
        }
    }
}

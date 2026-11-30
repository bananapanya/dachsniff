import AppKit
import FinderPlusCore

/// 태그 입력 칸(토큰 필드). 토큰 하나가 태그 하나이고, 입력하면 아는 태그 이름을 자동 완성한다.
///
/// 편집이 끝나면(Return, 쉼표, 포커스 이동) 이전 목록과 비교해 `onChange(added, removed)`를 부른다.
/// 실제 적용은 호출자가 한다.
final class TagTokenFieldController: NSObject, NSTokenFieldDelegate {
    let tokenField = NSTokenField()

    /// 편집이 끝나 태그가 더해지거나 빠졌을 때.
    var onChange: ((_ added: [FinderTag], _ removed: [FinderTag]) -> Void)?
    /// 자동 완성과 이름 해석에 쓰는 태그 목록.
    var knownTags: () -> [FinderTag] = { TagCenter.shared.knownTags }

    private var tags: [FinderTag] = []
    /// 사용자가 입력했지만 아직 적용하지 않은 변경이 있는지.
    private var hasPendingEdits = false

    override init() {
        super.init()
        tokenField.delegate = self
        tokenField.placeholderString = "태그 추가…"
        tokenField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        tokenField.tokenStyle = .rounded
        tokenField.completionDelay = 0.1
        tokenField.target = self
        tokenField.action = #selector(commit(_:))
        tokenField.setAccessibilityLabel("태그")
        tokenField.translatesAutoresizingMaskIntoConstraints = false
    }

    /// 표시할 태그. 사용자가 입력 중인 변경이 있으면 덮어쓰지 않는다(포커스만 있으면 덮어쓴다).
    func setTags(_ tags: [FinderTag]) {
        guard !hasPendingEdits else { return }
        self.tags = tags
        tokenField.objectValue = tags.map(\.name)
        tokenField.toolTip = tags.isEmpty ? nil : tags.map(\.name).joined(separator: ", ")
    }

    var isEditing: Bool { tokenField.currentEditor() != nil }

    // MARK: - 편집 완료

    @objc private func commit(_ sender: Any?) {
        applyEdits()
    }

    func controlTextDidChange(_ obj: Notification) {
        hasPendingEdits = true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        applyEdits()
    }

    private func applyEdits() {
        hasPendingEdits = false
        let known = TagCatalog.unique(tags + knownTags())
        let names = (tokenField.objectValue as? [Any] ?? []).compactMap { $0 as? String }
        let edited = TagCatalog.unique(names.compactMap { TagCatalog.resolve($0, known: known) })
        let change = TagCatalog.difference(from: tags, to: edited)
        // 해석 결과(대소문자 맞춤·중복 제거)를 칸에도 반영한다.
        tags = edited
        if names != edited.map(\.name), !isEditing {
            tokenField.objectValue = edited.map(\.name)
        }
        guard !change.added.isEmpty || !change.removed.isEmpty else { return }
        onChange?(change.added, change.removed)
    }

    // MARK: - NSTokenFieldDelegate

    func tokenField(
        _ tokenField: NSTokenField,
        completionsForSubstring substring: String,
        indexOfToken tokenIndex: Int,
        indexOfSelectedItem selectedIndex: UnsafeMutablePointer<Int>?
    ) -> [Any]? {
        selectedIndex?.pointee = -1
        return TagCatalog.completions(for: substring, known: knownTags(), excluding: tags)
    }

    func tokenField(_ tokenField: NSTokenField, shouldAdd tokens: [Any], at index: Int) -> [Any] {
        // 빈 이름과 줄바꿈이 든 이름은 받지 않는다.
        tokens.compactMap { $0 as? String }.compactMap { TagCatalog.resolve($0, known: knownTags())?.name }
    }

    func tokenField(_ tokenField: NSTokenField, hasMenuForRepresentedObject representedObject: Any) -> Bool {
        false
    }
}

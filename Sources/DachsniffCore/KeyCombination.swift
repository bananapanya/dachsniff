import Foundation

/// 키 코드와 수정 키의 조합. 전역 단축키 설정으로 저장한다.
///
/// `keyCode`는 가상 키 코드(kVK_*)이고 `modifiers`의 비트는 Carbon의 값(cmdKey 등)과 같다.
/// 그래서 `RegisterEventHotKey`에 그대로 넘길 수 있고, Core는 Carbon을 import하지 않아도 된다.
/// 키 코드는 자판 배치와 무관한 물리 키 위치다. 표시용 글자는 US 배치 기준이다.
public struct KeyCombination: Codable, Hashable {
    public struct Modifiers: OptionSet, Codable, Hashable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        public static let command = Modifiers(rawValue: 0x100)
        public static let shift = Modifiers(rawValue: 0x200)
        public static let option = Modifiers(rawValue: 0x800)
        public static let control = Modifiers(rawValue: 0x1000)

        /// 단축키에 쓸 수 있는 수정 키 전체.
        public static let all: Modifiers = [.command, .shift, .option, .control]
    }

    public var keyCode: UInt32
    public var modifiers: Modifiers

    public init(keyCode: UInt32, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(.all)
    }

    // MARK: - 검증

    /// 전역 단축키로 쓸 수 있는 조합인가.
    /// 이름을 아는 키만 허용한다. 글자 키는 ⌘·⌥·⌃ 중 하나가 있어야 한다(⇧만으로는 일반 입력과 구분되지 않는다).
    /// 기능 키(F1–F20)는 수정 키 없이도 된다.
    public var isValidGlobalHotKey: Bool {
        guard KeyCodeNames.label(for: keyCode) != nil else { return false }
        if KeyCodeNames.isFunctionKey(keyCode) { return true }
        return !modifiers.isDisjoint(with: [.command, .option, .control])
    }

    /// ⌘만 함께 누르는 조합(⌘Q, ⌘C, ⌘1). 거의 모든 앱이 메뉴 단축키로 쓴다. 기능 키와 Space는 아니다.
    public var isAppMenuShortcut: Bool {
        modifiers == [.command] && !KeyCodeNames.isFunctionKey(keyCode) && keyCode != KeyCodeNames.keyCode(for: "Space")
    }

    // MARK: - 표시

    /// macOS 표기. 수정 키는 ⌃⌥⇧⌘ 순서다. 예: `⌥Space`, `⌃⌘F`.
    public var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + (KeyCodeNames.label(for: keyCode) ?? "키 \(keyCode)")
    }

    // MARK: - 해석

    /// `⌥Space`, `⌃⌘F`, `ctrl+cmd+F`, `Option+Space` 같은 문자열을 읽는다. 읽을 수 없으면 nil.
    /// 수정 키 없이 키만 있는 문자열(`F5`)도 읽는다. 쓸 수 있는지는 `isValidGlobalHotKey`로 따로 본다.
    public init?(parsing text: String) {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        var modifiers: Modifiers = []
        scan: while let first = rest.first {
            if let symbol = Self.symbols[first] {
                modifiers.insert(symbol)
                rest = rest.dropFirst()
                continue
            }
            let lowered = rest.lowercased()
            for (word, modifier) in Self.words where lowered.hasPrefix(word + "+") {
                modifiers.insert(modifier)
                rest = rest.dropFirst(word.count + 1)
                continue scan
            }
            break
        }
        guard let code = KeyCodeNames.keyCode(for: rest.trimmingCharacters(in: .whitespaces)) else { return nil }
        self.init(keyCode: code, modifiers: modifiers)
    }

    private static let symbols: [Character: Modifiers] = [
        "⌃": .control, "⌥": .option, "⇧": .shift, "⌘": .command,
    ]

    private static let words: [(String, Modifiers)] = [
        ("control", .control), ("ctrl", .control), ("option", .option), ("opt", .option), ("alt", .option),
        ("shift", .shift), ("command", .command), ("cmd", .command),
    ]
}

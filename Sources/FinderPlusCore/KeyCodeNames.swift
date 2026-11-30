import Foundation

/// 가상 키 코드(kVK_*)와 표시 글자의 대응. US 배치 기준.
enum KeyCodeNames {
    /// 기능 키 코드 → 번호.
    private static let functionKeys: [UInt32: Int] = [
        122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10, 103: 11, 111: 12,
        105: 13, 107: 14, 113: 15, 106: 16, 64: 17, 79: 18, 80: 19, 90: 20,
    ]

    private static let table: [UInt32: String] = {
        var names: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
            12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4",
            22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O",
            32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\",
            43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 50: "`",
            36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 117: "⌦",
            115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
            65: "키패드 .", 67: "키패드 *", 69: "키패드 +", 75: "키패드 /", 78: "키패드 -", 81: "키패드 =", 76: "키패드 ↩",
            82: "키패드 0", 83: "키패드 1", 84: "키패드 2", 85: "키패드 3", 86: "키패드 4", 87: "키패드 5",
            88: "키패드 6", 89: "키패드 7", 91: "키패드 8", 92: "키패드 9",
        ]
        for (code, number) in functionKeys { names[code] = "F\(number)" }
        return names
    }()

    /// 글자 이름에서 코드를 찾기 위한 색인(소문자). 별칭 포함.
    private static let reverse: [String: UInt32] = {
        var map: [String: UInt32] = [:]
        for (code, name) in table { map[name.lowercased()] = code }
        let aliases: [String: UInt32] = [
            "return": 36, "enter": 36, "tab": 48, "esc": 53, "escape": 53, "delete": 51, "backspace": 51,
            "forwarddelete": 117, "left": 123, "right": 124, "down": 125, "up": 126,
            "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        ]
        return map.merging(aliases) { first, _ in first }
    }()

    static func label(for keyCode: UInt32) -> String? { table[keyCode] }

    static func keyCode(for name: String) -> UInt32? { reverse[name.lowercased()] }

    static func isFunctionKey(_ keyCode: UInt32) -> Bool { functionKeys[keyCode] != nil }
}

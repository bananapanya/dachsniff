import Testing
import Foundation
@testable import DachsniffCore

@Suite struct KeyCombinationTests {
    private let space: UInt32 = 49
    private let keyF: UInt32 = 3

    @Test func displayUsesMacSymbolsInStandardOrder() {
        #expect(KeyCombination(keyCode: space, modifiers: .option).displayString == "⌥Space")
        #expect(KeyCombination(keyCode: keyF, modifiers: [.command, .control]).displayString == "⌃⌘F")
        #expect(KeyCombination(keyCode: keyF, modifiers: [.command, .shift, .option, .control]).displayString == "⌃⌥⇧⌘F")
        #expect(KeyCombination(keyCode: 122, modifiers: []).displayString == "F1")
        #expect(KeyCombination(keyCode: 126, modifiers: .command).displayString == "⌘↑")
    }

    @Test func unknownKeyCodeStillDisplays() {
        #expect(KeyCombination(keyCode: 200, modifiers: .command).displayString == "⌘키 200")
    }

    @Test func parsesSymbolsAndWords() {
        #expect(KeyCombination(parsing: "⌥Space") == KeyCombination(keyCode: space, modifiers: .option))
        #expect(KeyCombination(parsing: "⌃⌘F") == KeyCombination(keyCode: keyF, modifiers: [.control, .command]))
        #expect(KeyCombination(parsing: "ctrl+cmd+f") == KeyCombination(keyCode: keyF, modifiers: [.control, .command]))
        #expect(KeyCombination(parsing: "Option+Space") == KeyCombination(keyCode: space, modifiers: .option))
        #expect(KeyCombination(parsing: " ⌘ + ") == nil)
        #expect(KeyCombination(parsing: "⌘⇧Return") == KeyCombination(keyCode: 36, modifiers: [.command, .shift]))
    }

    @Test func parsesPunctuationKeys() {
        #expect(KeyCombination(parsing: "⌘-") == KeyCombination(keyCode: 27, modifiers: .command))
        #expect(KeyCombination(parsing: "cmd+-") == KeyCombination(keyCode: 27, modifiers: .command))
        #expect(KeyCombination(parsing: "⌘\\") == KeyCombination(keyCode: 42, modifiers: .command))
    }

    @Test func rejectsGarbage() {
        #expect(KeyCombination(parsing: "") == nil)
        #expect(KeyCombination(parsing: "⌘") == nil)
        #expect(KeyCombination(parsing: "⌘Foo") == nil)
        #expect(KeyCombination(parsing: "meta+F") == nil)
    }

    @Test func displayAndParseRoundTripForEveryKnownKey() {
        for code in UInt32(0)..<130 where KeyCodeNames.label(for: code) != nil {
            let combination = KeyCombination(keyCode: code, modifiers: [.control, .option, .shift, .command])
            #expect(KeyCombination(parsing: combination.displayString) == combination, "키 코드 \(code)")
        }
    }

    @Test func validityNeedsRealModifierUnlessFunctionKey() {
        #expect(KeyCombination(keyCode: space, modifiers: .option).isValidGlobalHotKey)
        #expect(!KeyCombination(keyCode: space, modifiers: []).isValidGlobalHotKey)
        #expect(!KeyCombination(keyCode: keyF, modifiers: .shift).isValidGlobalHotKey)
        #expect(KeyCombination(keyCode: 96, modifiers: []).isValidGlobalHotKey)
        #expect(!KeyCombination(keyCode: 200, modifiers: .command).isValidGlobalHotKey)
    }

    @Test func commandWithOneKeyIsAnAppMenuShortcut() throws {
        for text in ["⌘Q", "⌘W", "⌘C", "⌘1", "⌘,"] {
            #expect(try #require(KeyCombination(parsing: text)).isAppMenuShortcut, "\(text)")
        }
        for text in ["⌘Space", "⌥⌘Q", "⌥Space", "⌃F", "⇧⌘F", "F5", "⌘F5"] {
            #expect(try !#require(KeyCombination(parsing: text)).isAppMenuShortcut, "\(text)")
        }
    }

    @Test func modifiersOutsideKnownBitsAreDropped() {
        let combination = KeyCombination(keyCode: keyF, modifiers: KeyCombination.Modifiers(rawValue: 0x100 | 0x400))
        #expect(combination.modifiers == .command)
    }

    @Test func codableRoundTrip() throws {
        let original = KeyCombination(keyCode: space, modifiers: [.option, .command])
        let data = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(KeyCombination.self, from: data) == original)
    }

    @Test func modifierBitsMatchCarbon() {
        #expect(KeyCombination.Modifiers.command.rawValue == 256)
        #expect(KeyCombination.Modifiers.shift.rawValue == 512)
        #expect(KeyCombination.Modifiers.option.rawValue == 2048)
        #expect(KeyCombination.Modifiers.control.rawValue == 4096)
    }
}

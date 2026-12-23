import Testing
import Foundation
@testable import DachsniffCore

@Suite struct BrowserStatusTextTests {
    private let gb = BrowserStatusText.bytes(2_000_000_000)

    @Test func showsFolderTotalWithoutSelection() {
        #expect(BrowserStatusText.items(total: 36, selected: 0, selectedBytes: nil, folderBytes: 2_000_000_000)
            == "36개 항목 · \(gb)")
        #expect(BrowserStatusText.items(total: 36, selected: 0, selectedBytes: nil, folderBytes: nil) == "36개 항목")
        #expect(BrowserStatusText.items(total: 12345, selected: 1000, selectedBytes: nil, folderBytes: nil) == "12,345개 중 1,000개 선택")
    }

    @Test func showsSelectionTotalWhenKnown() {
        #expect(BrowserStatusText.items(total: 36, selected: 2, selectedBytes: 2_000_000_000, folderBytes: 5)
            == "36개 중 2개 선택 · \(gb)")
        #expect(BrowserStatusText.items(total: 36, selected: 2, selectedBytes: nil, folderBytes: 5) == "36개 중 2개 선택")
    }

    @Test func selectedBytesNeedsEverySize() {
        let file = FileItem(url: URL(fileURLWithPath: "/a"), name: "a", isDirectory: false, size: 10)
        let sized = FileItem(url: URL(fileURLWithPath: "/b"), name: "b", isDirectory: true, size: 5)
        let unknown = FileItem(url: URL(fileURLWithPath: "/c"), name: "c", isDirectory: true)

        #expect(BrowserStatusText.selectedBytes([file, sized]) == 15)
        #expect(BrowserStatusText.selectedBytes([file, unknown]) == nil)
        #expect(BrowserStatusText.selectedBytes([]) == 0)
    }

    @Test func describesVolume() {
        #expect(BrowserStatusText.volume(name: "Macintosh HD", availableBytes: 2_000_000_000) == "Macintosh HD · \(gb) 사용 가능")
        #expect(BrowserStatusText.volume(name: nil, availableBytes: 2_000_000_000) == "\(gb) 사용 가능")
        #expect(BrowserStatusText.volume(name: "USB", availableBytes: nil) == "USB")
        #expect(BrowserStatusText.volume(name: nil, availableBytes: nil) == "")
    }
}

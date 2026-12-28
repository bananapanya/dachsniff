import AppKit
import Testing
@testable import Dachsniff
@testable import DachsniffCore

/// macOS 버전에 따라 달라진 동작.
extension BrowsingUITests {
    /// macOS 27에는 AFP가 없는데 Finder는 열 수 있다고 답한다. 시간 초과까지 기다리게 하지 않고 바로 알린다.
    @Test func unsupportedAFPFailsWithoutOpening() throws {
        var opened = false
        let connector = ServerConnector(environment: .init(
            isSupported: { $0 != .afp }, canOpen: { _ in true }, open: { _, _ in opened = true },
            notificationCenter: NotificationCenter(), mountedVolumes: { [] }, remountURL: { _ in nil }, isNetworkVolume: { _ in false }))
        var result: ServerConnectionResult?
        connector.connect(to: try ServerAddress(parsing: "afp://nas/data")) { result = $0 }
        guard case .failed(let message) = result else { Issue.record("바로 실패해야 한다"); return }
        #expect(message.contains("smb://nas"))
        #expect(!opened)
        #expect(!connector.isConnecting)
    }

    @Test func afpFollowsTheSystem() {
        let supported: Bool
        if #available(macOS 27, *) { supported = false } else { supported = true }
        #expect(ServerAddress.Scheme.afp.isSupportedBySystem == supported)
        #expect(ShareDiscovery.serviceTypes.contains("_afpovertcp._tcp.") == supported)
        #expect(ServerAddress.ParseError.unsupportedScheme("x").message.contains("afp://") == supported)
        #expect(ServerAddress.Scheme.smb.isSupportedBySystem)
    }

    /// macOS 27 SDK로 만든 앱에서 기본으로 숨는 그림 중 앱 아이콘과 테마 색은 남긴다.
    @Test func meaningfulMenuImagesStayVisible() throws {
        guard #available(macOS 27, *) else { return }
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let openWith = OpenWithMenu(urls: [folder.appendingPathComponent("a.txt")])
        openWith.populate()
        let themes = try #require(ThemeMenu.themeItem().submenu)
        let shown = (openWith.items + themes.items).filter { $0.image != nil }
        #expect(!shown.isEmpty)
        #expect(shown.allSatisfy { $0.preferredImageVisibility == .visible })
    }

    /// 메뉴를 여는 것만으로 다른 앱이 올린 클립보드 내용을 읽지 않는다.
    @Test func pasteMenuDoesNotReadProtectedPasteboard() throws {
        let folder = try temporaryFolder(["a.txt"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.txt")
        let pasteboard = NSPasteboard(name: .init("local.dachsniff.tests.protected.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        final class Provider: NSObject, NSPasteboardItemDataProvider {
            var url: URL
            var reads = 0
            init(_ url: URL) { self.url = url }
            func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
                reads += 1
                item.setString(url.absoluteString, forType: type)
            }
        }
        let provider = Provider(file)
        func offer(_ type: NSPasteboard.PasteboardType) {
            let item = NSPasteboardItem()
            item.setDataProvider(provider, forTypes: [type])
            pasteboard.clearContents()
            pasteboard.writeObjects([item])
        }
        let service = PasteboardService(pasteboard: pasteboard, asksBeforeReading: { _ in true })

        offer(.fileURL)
        #expect(service.canPaste)
        #expect(provider.reads == 0)
        #expect(service.pendingTransfer(forceMove: false) != nil)
        #expect(provider.reads > 0)

        provider.reads = 0
        offer(.string)
        #expect(!service.canPaste)
        #expect(provider.reads == 0)

        // 직접 복사한 것은 읽지 않고도 파일이 사라진 것을 안다.
        service.copy([file])
        #expect(service.canPaste)
        try FileManager.default.removeItem(at: file)
        #expect(!service.canPaste)
    }
}

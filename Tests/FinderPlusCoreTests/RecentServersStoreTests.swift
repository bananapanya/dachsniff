import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class RecentServersStoreTests {
    private let root: URL
    private let fileURL: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-\(UUID().uuidString)", isDirectory: true)
        fileURL = root.appendingPathComponent("state/recent-servers.json")
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func address(_ text: String) throws -> ServerAddress {
        try ServerAddress(parsing: text)
    }

    @Test func startsEmptyWithoutFile() {
        #expect(RecentServersStore(fileURL: fileURL).items.isEmpty)
    }

    @Test func recordsMostRecentFirst() throws {
        let store = RecentServersStore(fileURL: fileURL)
        store.record(try address("smb://a/x"))
        store.record(try address("afp://b/y"))
        #expect(store.items == ["afp://b/y", "smb://a/x"])
    }

    @Test func movesExistingAddressToFrontIgnoringCase() throws {
        let store = RecentServersStore(fileURL: fileURL)
        store.record(try address("smb://a/x"))
        store.record(try address("smb://b/y"))
        store.record(try address("SMB://A/x"))
        #expect(store.items == ["smb://a/x", "smb://b/y"])
    }

    @Test func neverStoresPassword() throws {
        let store = RecentServersStore(fileURL: fileURL)
        store.record(try address("smb://kim:s3cret@nas/share"))
        #expect(store.items == ["smb://kim@nas/share"])
        let saved = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(!saved.contains("s3cret"))
    }

    @Test func dropsOldestBeyondLimit() throws {
        let store = RecentServersStore(fileURL: fileURL, maxCount: 2)
        for host in ["a", "b", "c"] { store.record(try address("smb://\(host)")) }
        #expect(store.items == ["smb://c", "smb://b"])
    }

    @Test func persistsAcrossInstances() throws {
        let store = RecentServersStore(fileURL: fileURL)
        store.record(try address("smb://a"))
        store.record(try address("nfs://b/export"))
        #expect(RecentServersStore(fileURL: fileURL).items == ["nfs://b/export", "smb://a"])
        #expect(store.lastSaveError == nil)
    }

    @Test func removeAndClear() throws {
        let store = RecentServersStore(fileURL: fileURL)
        store.record(try address("smb://a"))
        store.record(try address("smb://b"))
        #expect(store.remove("SMB://A"))
        #expect(!store.remove("smb://zzz"))
        #expect(store.items == ["smb://b"])
        store.clear()
        #expect(RecentServersStore(fileURL: fileURL).items.isEmpty)
    }

    @Test func ignoresCorruptFile() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: fileURL)
        let store = RecentServersStore(fileURL: fileURL)
        #expect(store.items.isEmpty)
        store.record(try address("smb://a"))
        #expect(RecentServersStore(fileURL: fileURL).items == ["smb://a"])
    }

    @Test func sanitizesLoadedEntries() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let json = #"{"version":1,"servers":["https://web","SMB://NAS/a","smb://nas/a","smb://kim:pw@host/x"]}"#
        try Data(json.utf8).write(to: fileURL)
        #expect(RecentServersStore(fileURL: fileURL).items == ["smb://nas/a", "smb://kim@host/x"])
    }

    @Test func notifiesObservers() throws {
        let store = RecentServersStore(fileURL: fileURL)
        var received: [[String]] = []
        let observation = store.observe { received.append($0) }
        store.record(try address("smb://a"))
        store.clear()
        #expect(received == [["smb://a"], []])
        observation.cancel()
        store.record(try address("smb://b"))
        #expect(received.count == 2)
    }
}

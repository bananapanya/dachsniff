import Foundation
import Testing
@testable import DachsniffCore

@Suite("PaneLayoutStore")
struct PaneLayoutStoreTests {
    typealias F = PaneFixture

    /// 테스트마다 새 임시 디렉터리를 만들고 끝나면 지운다.
    private func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaneLayoutStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory)
    }

    private func sampleState() throws -> WorkspaceState {
        var layout = PaneLayout(url: F.a)
        let added = layout.splitPane(layout.activePaneID, axis: .stacked, url: F.b)
        #expect(added != nil)
        return WorkspaceState(windows: [WindowState(layout: layout, sidebarWidth: 180)])
    }

    @Test func saveThenLoadCreatesParentDirectory() throws {
        try withTemporaryDirectory { directory in
            let store = PaneLayoutStore(fileURL: directory.appendingPathComponent("nested/state/layout.json"))
            let state = try sampleState()

            try store.save(state)

            #expect(store.load() == state)
        }
    }

    @Test func saveOverwritesPreviousState() throws {
        try withTemporaryDirectory { directory in
            let store = PaneLayoutStore(fileURL: directory.appendingPathComponent("layout.json"))
            try store.save(try sampleState())
            let second = WorkspaceState(windows: [WindowState(layout: PaneLayout(url: F.home))])

            try store.save(second)

            #expect(store.load() == second)
        }
    }

    /// 깨졌거나 더 새로운 버전이 쓴 파일은 다음 저장이 덮어쓰기 전에 사본으로 남는다.
    @Test func unreadableFileIsKeptAsBackup() throws {
        try withTemporaryDirectory { directory in
            let file = directory.appendingPathComponent("layout.json")
            let store = PaneLayoutStore(fileURL: file)
            try store.save(try sampleState())
            let broken = Data(try Data(contentsOf: file).dropLast(20))
            try broken.write(to: file)

            #expect(store.load() == nil)
            try store.save(try sampleState())

            #expect(try Data(contentsOf: file.appendingPathExtension("bak")) == broken)
            #expect(store.load() != nil)
        }
    }

    @Test func missingFileLoadsNil() throws {
        try withTemporaryDirectory { directory in
            let store = PaneLayoutStore(fileURL: directory.appendingPathComponent("absent.json"))

            #expect(store.load() == nil)
        }
    }

    @Test(arguments: ["", "{", #"{"version":1}"#, #"{"version":1,"windows":7}"#, "\u{0}\u{1}binary"])
    func corruptFileLoadsNil(contents: String) throws {
        try withTemporaryDirectory { directory in
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let fileURL = directory.appendingPathComponent("layout.json")
            try Data(contents.utf8).write(to: fileURL)

            #expect(PaneLayoutStore(fileURL: fileURL).load() == nil)
        }
    }
}

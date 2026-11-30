import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class FavoritesStoreTests {
    private let root: URL
    private let fileURL: URL
    private let alpha: URL
    private let beta: URL
    private let gamma: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("finderplus-\(UUID().uuidString)", isDirectory: true)
        fileURL = root.appendingPathComponent("state/favorites.json")
        alpha = root.appendingPathComponent("alpha", isDirectory: true)
        beta = root.appendingPathComponent("beta", isDirectory: true)
        gamma = root.appendingPathComponent("gamma", isDirectory: true)
        for folder in [alpha, beta, gamma] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeStore(defaults: [URL]? = nil) -> FavoritesStore {
        FavoritesStore(fileURL: fileURL, defaults: defaults ?? [alpha, beta])
    }

    private func paths(_ store: FavoritesStore) -> [String] {
        store.items.map(\.lastPathComponent)
    }

    // MARK: - 첫 실행과 복원

    @Test func seedsExistingDefaultsOnFirstRun() {
        let missing = root.appendingPathComponent("missing", isDirectory: true)
        let store = makeStore(defaults: [alpha, missing, beta])

        #expect(paths(store) == ["alpha", "beta"])
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test func standardDefaultsListFinderFolders() {
        let names = FavoritesStore.standardDefaults().map(\.path)

        #expect(names.first == FileManager.default.homeDirectoryForCurrentUser.path)
        #expect(names.last == "/Applications")
        #expect(names.count == 5)
    }

    @Test func persistsAcrossInstances() {
        let store = makeStore()
        store.add(gamma, at: 0)
        store.remove(alpha)

        let reloaded = makeStore(defaults: [])
        #expect(paths(reloaded) == ["gamma", "beta"])
    }

    @Test func keepsMissingFoldersFromFile() throws {
        let store = makeStore()
        store.add(gamma)
        try FileManager.default.removeItem(at: gamma)

        let reloaded = makeStore(defaults: [])
        #expect(paths(reloaded) == ["alpha", "beta", "gamma"])
    }

    @Test func emptyListStaysEmpty() {
        let store = makeStore()
        store.remove(alpha)
        store.remove(beta)

        #expect(makeStore().items.isEmpty)
    }

    @Test func corruptFileFallsBackToDefaults() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: fileURL)

        let store = makeStore()
        #expect(paths(store) == ["alpha", "beta"])

        // 다음 변경 때 올바른 파일로 덮어쓴다.
        store.add(gamma)
        #expect(paths(makeStore(defaults: [])) == ["alpha", "beta", "gamma"])
    }

    @Test func wrongShapeFallsBackToDefaults() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"["/tmp"]"#.utf8).write(to: fileURL)

        #expect(paths(makeStore()) == ["alpha", "beta"])
    }

    // MARK: - 추가

    @Test func addsAtEndByDefault() {
        let store = makeStore()

        #expect(store.add(gamma))
        #expect(paths(store) == ["alpha", "beta", "gamma"])
    }

    @Test func addsAtIndexAndClampsOutOfRange() {
        let store = makeStore(defaults: [alpha])

        #expect(store.add(beta, at: 0))
        #expect(store.add(gamma, at: 99))
        #expect(paths(store) == ["beta", "alpha", "gamma"])
    }

    @Test func rejectsDuplicatesByStandardizedPath() {
        let store = makeStore()
        let sameAlpha = beta.appendingPathComponent("../alpha/", isDirectory: true)

        #expect(store.contains(sameAlpha))
        #expect(!store.add(sameAlpha))
        #expect(!store.add(URL(fileURLWithPath: alpha.path + "/")))
        #expect(store.items.count == 2)
    }

    @Test func rejectsFilesMissingPathsAndPackages() throws {
        let store = makeStore()
        let file = root.appendingPathComponent("file.txt")
        try Data("x".utf8).write(to: file)
        let package = root.appendingPathComponent("Thing.app", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)

        #expect(!store.add(file))
        #expect(!store.add(root.appendingPathComponent("missing", isDirectory: true)))
        #expect(!store.add(package))
        #expect(!store.add(URL(string: "https://example.com/")!))
        #expect(store.items.count == 2)
    }

    @Test func acceptsSymlinkToFolder() throws {
        let store = makeStore()
        let link = root.appendingPathComponent("link-to-gamma")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: gamma)

        #expect(store.add(link))
    }

    // MARK: - 제거와 이동

    @Test func removesByPath() {
        let store = makeStore()

        #expect(store.remove(URL(fileURLWithPath: alpha.path)))
        #expect(!store.remove(gamma))
        #expect(paths(store) == ["beta"])
    }

    @Test func movesDownUsingInsertionIndex() {
        let store = makeStore(defaults: [alpha, beta, gamma])

        // 첫 항목을 끝으로: 옮기기 전 기준 삽입 위치는 count.
        #expect(store.move(from: 0, to: 3))
        #expect(paths(store) == ["beta", "gamma", "alpha"])
    }

    @Test func movesUp() {
        let store = makeStore(defaults: [alpha, beta, gamma])

        #expect(store.move(from: 2, to: 0))
        #expect(paths(store) == ["gamma", "alpha", "beta"])
    }

    @Test func moveToSamePlaceOrOutOfRangeDoesNothing() {
        let store = makeStore(defaults: [alpha, beta, gamma])

        #expect(!store.move(from: 1, to: 1))
        #expect(!store.move(from: 1, to: 2))
        #expect(!store.move(from: 5, to: 0))
        #expect(!store.move(from: 0, to: 4))
        #expect(paths(store) == ["alpha", "beta", "gamma"])
    }

    @Test func movePersists() {
        let store = makeStore(defaults: [alpha, beta, gamma])
        store.move(from: 0, to: 2)

        #expect(paths(makeStore(defaults: [])) == ["beta", "alpha", "gamma"])
    }

    // MARK: - 알림

    @Test func notifiesObserversOnlyOnChange() {
        let store = makeStore()
        var first: [[String]] = []
        var second = 0
        let observation = store.observe { first.append($0.map(\.lastPathComponent)) }
        let other = store.observe { _ in second += 1 }

        store.add(gamma)
        store.add(gamma)
        store.move(from: 2, to: 0)
        store.remove(beta)

        #expect(first == [["alpha", "beta", "gamma"], ["gamma", "alpha", "beta"], ["gamma", "alpha"]])
        #expect(second == 3)
        _ = observation
        _ = other
    }

    @Test func cancelledObservationStopsNotifying() {
        let store = makeStore()
        var count = 0
        let observation = store.observe { _ in count += 1 }

        store.add(gamma)
        observation.cancel()
        store.remove(gamma)

        #expect(count == 1)
    }

    @Test func releasedObservationStopsNotifying() {
        let store = makeStore()
        var count = 0
        var observation: Observation? = store.observe { _ in count += 1 }

        store.add(gamma)
        observation = nil
        store.remove(gamma)

        #expect(count == 1)
        #expect(observation == nil)
    }

    @Test func reportsSaveFailureButKeepsWorking() throws {
        // 저장 위치의 부모가 파일이면 폴더를 만들 수 없어 저장에 실패한다.
        let blocker = root.appendingPathComponent("blocker")
        try Data().write(to: blocker)
        let store = FavoritesStore(fileURL: blocker.appendingPathComponent("favorites.json"), defaults: [alpha])

        #expect(store.add(beta))
        #expect(store.lastSaveError != nil)
        #expect(paths(store) == ["alpha", "beta"])
    }
}

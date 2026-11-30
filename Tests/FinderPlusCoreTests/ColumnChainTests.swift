import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct ColumnChainTests {
    private func url(_ path: String) -> URL { URL(fileURLWithPath: path, isDirectory: true) }
    private func paths(_ urls: [URL]) -> [String] { urls.map(\.path) }

    // MARK: - directories

    @Test func chainFromRootToDescendant() throws {
        let chain = try #require(ColumnChain.directories(from: url("/Users/me"), to: url("/Users/me/a/b")))
        #expect(paths(chain) == ["/Users/me", "/Users/me/a", "/Users/me/a/b"])
    }

    @Test func chainToRootItselfIsSingleColumn() throws {
        let chain = try #require(ColumnChain.directories(from: url("/Users/me/"), to: url("/Users/me")))
        #expect(paths(chain) == ["/Users/me"])
    }

    @Test func chainFromVolumeRoot() throws {
        let chain = try #require(ColumnChain.directories(from: url("/"), to: url("/Users/me")))
        #expect(paths(chain) == ["/", "/Users", "/Users/me"])
    }

    @Test func targetOutsideRootHasNoChain() {
        #expect(ColumnChain.directories(from: url("/Users/me"), to: url("/Users")) == nil)
        #expect(ColumnChain.directories(from: url("/Users/me"), to: url("/Users/meow")) == nil)
        #expect(ColumnChain.directories(from: url("/Users/me"), to: url("/Applications")) == nil)
    }

    @Test func dotComponentsAreStandardized() throws {
        let chain = try #require(ColumnChain.directories(from: url("/Users/me"), to: url("/Users/me/a/../b/./c")))
        #expect(paths(chain) == ["/Users/me", "/Users/me/b", "/Users/me/b/c"])
    }

    @Test func koreanNormalizationDoesNotBreakChain() throws {
        let nfd = "/tmp/한글".decomposedStringWithCanonicalMapping
        let nfc = "/tmp/한글/문서".precomposedStringWithCanonicalMapping
        let chain = try #require(ColumnChain.directories(from: url(nfd), to: url(nfc)))
        #expect(chain.count == 2)
        #expect(ColumnChain.isSame(chain[0], url(nfd)))
        #expect(ColumnChain.isSame(chain[1], url(nfc)))
    }

    // MARK: - plan

    @Test func planKeepsRootForDescendantAndReusesCommonColumns() {
        let existing = [url("/r"), url("/r/a"), url("/r/a/b")]
        let plan = ColumnChain.plan(showing: url("/r/a/c"), currentRoot: url("/r"), existing: existing)
        #expect(plan.root.path == "/r")
        #expect(paths(plan.directories) == ["/r", "/r/a", "/r/a/c"])
        #expect(plan.reusableCount == 2)
    }

    @Test func planGoingUpWithinRootDropsDeeperColumns() {
        let existing = [url("/r"), url("/r/a"), url("/r/a/b")]
        let plan = ColumnChain.plan(showing: url("/r/a"), currentRoot: url("/r"), existing: existing)
        #expect(paths(plan.directories) == ["/r", "/r/a"])
        #expect(plan.reusableCount == 2)
    }

    @Test func planOutsideRootMakesTargetTheNewRoot() {
        let existing = [url("/r"), url("/r/a")]
        let plan = ColumnChain.plan(showing: url("/other/x"), currentRoot: url("/r"), existing: existing)
        #expect(plan.root.path == "/other/x")
        #expect(paths(plan.directories) == ["/other/x"])
        #expect(plan.reusableCount == 0)
    }

    @Test func planAboveRootMakesTargetTheNewRoot() {
        let plan = ColumnChain.plan(showing: url("/r"), currentRoot: url("/r/a"), existing: [url("/r/a")])
        #expect(plan.root.path == "/r")
        #expect(paths(plan.directories) == ["/r"])
        #expect(plan.reusableCount == 0)
    }

    @Test func explicitRootWins() {
        let plan = ColumnChain.plan(showing: url("/r/a/b"), root: url("/"), currentRoot: url("/r/a"), existing: [url("/r/a")])
        #expect(paths(plan.directories) == ["/", "/r", "/r/a", "/r/a/b"])
        #expect(plan.reusableCount == 0)
    }

    @Test func explicitRootNotAboveTargetFallsBackToCurrentRoot() {
        let plan = ColumnChain.plan(showing: url("/r/a"), root: url("/x"), currentRoot: url("/r"), existing: [url("/r")])
        #expect(paths(plan.directories) == ["/r", "/r/a"])
        #expect(plan.reusableCount == 1)
    }

    @Test func planWithoutCurrentRoot() {
        let plan = ColumnChain.plan(showing: url("/r/a"), currentRoot: nil, existing: [])
        #expect(paths(plan.directories) == ["/r/a"])
        #expect(plan.reusableCount == 0)
    }

    // MARK: - follower

    @Test func followerDependsOnSelection() {
        let folder = FileItem(url: url("/r/a"), name: "a", isDirectory: true)
        let app = FileItem(url: url("/r/X.app"), name: "X.app", isDirectory: true, isPackage: true)
        let file = FileItem(url: URL(fileURLWithPath: "/r/f.txt"), name: "f.txt", isDirectory: false)

        #expect(ColumnFollower(selection: []) == .none)
        #expect(ColumnFollower(selection: [folder]) == .directory(folder.url))
        #expect(ColumnFollower(selection: [file]) == .preview(file))
        #expect(ColumnFollower(selection: [app]) == .preview(app))
        #expect(ColumnFollower(selection: [folder, file]) == .none)
    }
}

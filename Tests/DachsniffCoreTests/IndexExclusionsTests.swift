import Testing
@testable import DachsniffCore

@Suite struct IndexExclusionsTests {
    private let exclusions = IndexExclusions(paths: ["/Volumes", "/Users/me/Library/Containers"])

    @Test func coversOnlyTheContentsOfExcludedFolders() {
        #expect(exclusions.coversContents("/Users/me/Library/Containers/app/Data/a.txt", roots: ["/"]))
        #expect(exclusions.coversContents("/Users/me/Library/Containers/app", roots: ["/"]))
        #expect(!exclusions.coversContents("/Users/me/Library/Containers", roots: ["/"]))
        #expect(!exclusions.coversContents("/Users/me/Library/Containers2/a", roots: ["/"]))
        #expect(!exclusions.coversContents("/Users/me/Library", roots: ["/"]))
        #expect(!exclusions.coversContents("/", roots: ["/"]))
    }

    @Test func rootsInsideExcludedFoldersStayIndexed() {
        #expect(!exclusions.coversContents("/Volumes/USB/a.txt", roots: ["/", "/Volumes/USB"]))
        #expect(!exclusions.coversContents("/Volumes/USB", roots: ["/", "/Volumes/USB"]))
        #expect(exclusions.coversContents("/Volumes/Other/a.txt", roots: ["/", "/Volumes/USB"]))
    }

    @Test func promptingPathsAreUnderHome() {
        let paths = IndexExclusions.promptingPaths(home: "/Users/me/")
        #expect(paths.contains("/Users/me/Library/Containers"))
        #expect(paths.allSatisfy { $0.hasPrefix("/Users/me/") })
        #expect(!paths.contains("/Users/me/Documents"))
    }
}

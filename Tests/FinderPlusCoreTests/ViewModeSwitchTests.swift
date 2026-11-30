import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct ViewModeSwitchTests {
    private let home = URL(fileURLWithPath: "/Users/kim", isDirectory: true)

    private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

    @Test func columnShowsSearchResultsAsList() {
        #expect(ViewModeSwitch.effectiveMode(.column, isShowingSearchResults: true) == .list)
        #expect(ViewModeSwitch.effectiveMode(.column, isShowingSearchResults: false) == .column)
        #expect(ViewModeSwitch.effectiveMode(.icon, isShowingSearchResults: true) == .icon)
        #expect(ViewModeSwitch.effectiveMode(.gallery, isShowingSearchResults: true) == .gallery)
    }

    @Test func selectionKeepsOnlyChildrenOfTheFolder() {
        let folder = url("/Users/kim/문서")
        let selection = [url("/Users/kim/문서/a.txt"), url("/Users/kim/문서"), url("/Users/kim/사진/b.png"),
                         url("/Users/kim/문서/c/")]

        #expect(ViewModeSwitch.retainedSelection(selection, in: folder).map(\.lastPathComponent) == ["a.txt", "c"])
    }

    @Test func selectionMatchesDecomposedFolderNames() {
        let folder = url("/tmp/" + "문서".decomposedStringWithCanonicalMapping)
        let child = url("/tmp/" + "문서".precomposedStringWithCanonicalMapping + "/a")

        #expect(ViewModeSwitch.retainedSelection([child], in: folder) == [child])
    }

    @Test func columnRootIsHomeForFoldersUnderHome() {
        #expect(ViewModeSwitch.columnRoot(for: url("/Users/kim/문서/프로젝트"), home: home).path == "/Users/kim")
        #expect(ViewModeSwitch.columnRoot(for: home, home: home).path == "/Users/kim")
    }

    @Test func columnRootIsVolumeTopElsewhere() {
        #expect(ViewModeSwitch.columnRoot(for: url("/Volumes/외장/자료/2024"), home: home).path == "/Volumes/외장")
        #expect(ViewModeSwitch.columnRoot(for: url("/Applications/Utilities"), home: home).path == "/")
        #expect(ViewModeSwitch.columnRoot(for: url("/Users/lee"), home: home).path == "/")
        #expect(ViewModeSwitch.columnRoot(for: url("/"), home: home).path == "/")
    }

    @Test func iconSizeStepsMoveToNeighbours() {
        #expect(ViewModeSwitch.steppedIconSize(from: 64, larger: true) == 96)
        #expect(ViewModeSwitch.steppedIconSize(from: 64, larger: false) == 48)
        #expect(ViewModeSwitch.steppedIconSize(from: 70, larger: false) == 64)
        #expect(ViewModeSwitch.steppedIconSize(from: 512, larger: true) == nil)
        #expect(ViewModeSwitch.steppedIconSize(from: 16, larger: false) == nil)
    }
}

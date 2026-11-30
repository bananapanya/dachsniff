import Testing
import Foundation
@testable import FinderPlusCore

@Suite final class FileDropPlannerTests {
    private let sandbox: FileOperationSandbox

    init() throws {
        sandbox = try FileOperationSandbox()
    }

    @Test func sameVolumeMovesAndModifiersForceTheIntent() throws {
        let file = try sandbox.file("src/a.txt")
        let dest = try sandbox.folder("dest")

        #expect(FileDropPlanner.decide(sources: [file], into: dest) == .transfer(.move))
        #expect(FileDropPlanner.decide(sources: [file], into: dest, optionKey: true) == .transfer(.copy))
        #expect(FileDropPlanner.decide(sources: [file], into: dest, commandKey: true) == .transfer(.move))
        // ⌥⌘는 ⌥가 이긴다(`TransferIntent.forDrop`과 같다).
        #expect(FileDropPlanner.decide(sources: [file], into: dest, optionKey: true, commandKey: true) == .transfer(.copy))
    }

    @Test func copiesWhenTheSourceDoesNotAllowMoving() throws {
        let file = try sandbox.file("src/a.txt")
        let dest = try sandbox.folder("dest")

        #expect(FileDropPlanner.decide(sources: [file], into: dest, sourceAllowsMove: false) == .transfer(.copy))
        #expect(FileDropPlanner.decide(sources: [file], into: dest, commandKey: true, sourceAllowsMove: false) == .transfer(.copy))
    }

    @Test func refusesDroppingAFolderOntoItselfOrIntoItsDescendant() throws {
        let folder = try sandbox.folder("src/dir")
        let inner = try sandbox.folder("src/dir/inner")
        let other = try sandbox.file("src/a.txt")

        #expect(FileDropPlanner.decide(sources: [folder], into: folder) == .refuse)
        #expect(FileDropPlanner.decide(sources: [folder], into: inner) == .refuse)
        #expect(FileDropPlanner.decide(sources: [folder], into: inner, optionKey: true) == .refuse)
        // 여러 항목 중 하나라도 그러면 받지 않는다.
        #expect(FileDropPlanner.decide(sources: [other, folder], into: inner) == .refuse)
    }

    @Test func refusesMovingItemsIntoTheFolderTheyAreAlreadyIn() throws {
        let file = try sandbox.file("src/a.txt")
        let other = try sandbox.file("elsewhere/b.txt")
        let src = sandbox.url("src")

        #expect(FileDropPlanner.decide(sources: [file], into: src) == .refuse)
        // 복사는 "복사본"을 만드므로 받는다(Finder에서 ⌥ 끌기와 같다).
        #expect(FileDropPlanner.decide(sources: [file], into: src, optionKey: true) == .transfer(.copy))
        // 일부만 이미 그 폴더에 있으면 나머지는 옮길 수 있다.
        #expect(FileDropPlanner.decide(sources: [file, other], into: src) == .transfer(.move))
    }

    @Test func refusesMissingOrNonFolderTargetsAndEmptyDrags() throws {
        let file = try sandbox.file("src/a.txt")
        let target = try sandbox.file("src/b.txt")

        #expect(FileDropPlanner.decide(sources: [], into: sandbox.root) == .refuse)
        #expect(FileDropPlanner.decide(sources: [file], into: target) == .refuse)
        #expect(FileDropPlanner.decide(sources: [file], into: sandbox.url("없는 폴더")) == .refuse)
    }

    @Test func followsASymbolicLinkToAFolder() throws {
        let file = try sandbox.file("src/a.txt")
        let dest = try sandbox.folder("dest")
        let link = sandbox.url("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dest)

        #expect(FileDropPlanner.decide(sources: [file], into: link) == .transfer(.move))
        #expect(FileDropPlanner.decide(sources: [dest], into: link) == .refuse)
    }

    @Test func decisionExposesItsIntent() {
        #expect(FileDropDecision.refuse.intent == nil)
        #expect(FileDropDecision.transfer(.copy).intent == .copy)
    }
}

import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct InfoTextTests {
    private let korean = Locale(identifier: "ko_KR")

    @Test func sizeDescriptionGroupsDigitsAndAddsDiskSize() {
        let text = InfoText.sizeDescription(logical: 1_234_567, onDisk: 1_253_376, locale: korean)

        #expect(text.hasPrefix("1,234,567바이트(디스크 상의 "))
        #expect(text.hasSuffix(")"))
    }

    @Test func sizeDescriptionForFoldersCountsItems() {
        let text = InfoText.sizeDescription(logical: 10, onDisk: nil, itemCount: 1_200, locale: korean)

        #expect(text == "10바이트, 항목 1,200개")
    }

    @Test func zeroBytesIsSpelledOut() {
        #expect(InfoText.shortSize(0) == "0바이트")
        #expect(!InfoText.shortSize(4096).isEmpty)
    }

    @Test func summaryTitleMentionsFoldersOnlyWhenMixed() {
        #expect(InfoText.summaryTitle(count: 3, folderCount: 1) == "항목 3개(폴더 1개)")
        #expect(InfoText.summaryTitle(count: 2, folderCount: 0) == "항목 2개")
        #expect(InfoText.summaryTitle(count: 2, folderCount: 2) == "항목 2개")
    }

    @Test func commonParentPathOnlyForSameFolder() {
        let a = URL(fileURLWithPath: "/tmp/x/a.txt")
        let b = URL(fileURLWithPath: "/tmp/x/b", isDirectory: true)
        let c = URL(fileURLWithPath: "/tmp/y/c.txt")

        #expect(InfoText.commonParentPath([a, b]) == "/tmp/x")
        #expect(InfoText.commonParentPath([a, c]) == nil)
        #expect(InfoText.commonParentPath([]) == nil)
    }

    @Test func cloudDescriptions() {
        #expect(InfoText.cloudDescription(.notInCloud) == nil)
        #expect(InfoText.cloudDescription(CloudSyncInfo(state: .downloading(percent: 41.6))) == "다운로드 중(42%)")
        #expect(InfoText.cloudDescription(CloudSyncInfo(state: .uploading(percent: nil))) == "업로드 중…")
        #expect(InfoText.cloudDescription(CloudSyncInfo(state: .error(nil))) == "동기화 오류")
        #expect(InfoText.cloudDescription(CloudSyncInfo(state: .error("디스크 부족"))) == "동기화 오류: 디스크 부족")
        #expect(InfoText.cloudDescription(CloudSyncInfo(state: .notDownloaded, isShared: true))?.hasSuffix(" · 공유됨") == true)
    }

    @Test func permissionChoicesOfferDropBoxOnlyForFolders() {
        #expect(FileAccess.choices(isDirectory: true) == FileAccess.allCases)
        #expect(FileAccess.choices(isDirectory: false) == [.readWrite, .readOnly, .none])
        #expect(FileAccess.choices(isDirectory: false, current: .writeOnly) == FileAccess.allCases)
    }
}

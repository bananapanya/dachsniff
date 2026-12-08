import Testing
import Foundation
@testable import DachsniffCore

@Suite struct InstallLocationTests {
    private let home = "/Users/kim"

    private func classify(_ path: String, readOnly: Bool = false) -> InstallLocation {
        InstallLocation.classify(bundlePath: path, home: home, isOnReadOnlyVolume: readOnly)
    }

    @Test func applicationsFoldersAreInstalled() {
        #expect(classify("/Applications/Dachsniff.app") == .installed)
        #expect(classify("/Users/kim/Applications/Dachsniff.app") == .installed)
        #expect(classify("/Applications/Tools/Dachsniff.app") == .installed)
    }

    @Test func diskImageIsMisplaced() {
        #expect(classify("/Volumes/Dachsniff/Dachsniff.app", readOnly: true) == .misplaced)
        // 쓸 수 있는 외장 디스크에 둔 것은 사용자가 고른 자리라 묻지 않는다.
        #expect(classify("/Volumes/USB/Dachsniff.app", readOnly: false) == .other)
    }

    @Test func downloadsAndTranslocationAreMisplaced() {
        #expect(classify("/Users/kim/Downloads/Dachsniff.app") == .misplaced)
        #expect(classify("/Users/kim/Downloads/Dachsniff-0.4.0/Dachsniff.app") == .misplaced)
        let translocated = "/private/var/folders/x1/abc/T/AppTranslocation/1F2E3D/d/Dachsniff.app"
        #expect(classify(translocated, readOnly: true) == .misplaced)
    }

    @Test func developmentBuildsAreLeftAlone() {
        #expect(classify("/Users/kim/Work/dachsniff/build/Dachsniff.app") == .other)
        #expect(classify("/Users/kim/Desktop/Dachsniff.app") == .other)
        // 이름만 비슷한 폴더는 응용 프로그램 폴더가 아니다.
        #expect(classify("/ApplicationsOld/Dachsniff.app") == .other)
        #expect(classify("/Users/kim/DownloadsOld/Dachsniff.app") == .other)
    }

    @Test func volumeRoot() {
        #expect(InstallLocation.volumeRoot(of: "/Volumes/Dachsniff/Dachsniff.app") == "/Volumes/Dachsniff")
        #expect(InstallLocation.volumeRoot(of: "/Volumes/Dachsniff 1/Dachsniff.app") == "/Volumes/Dachsniff 1")
        #expect(InstallLocation.volumeRoot(of: "/Applications/Dachsniff.app") == nil)
        #expect(InstallLocation.volumeRoot(of: "/Volumes/Dachsniff") == nil)
    }
}

import Testing
@testable import DachsniffCore

@Suite struct FullDiskAccessProbeTests {
    private func granted(_ system: [FullDiskAccessProbe.Outcome], _ user: [FullDiskAccessProbe.Outcome], folders: Bool) -> Bool {
        FullDiskAccessProbe.isGranted(system: system, user: { user }, allowsFolderGrants: folders)
    }

    @Test(arguments: [true, false]) func openedSystemFileMeansFullAccess(folders: Bool) {
        #expect(granted([.denied, .opened], [.denied], folders: folders))
    }

    /// 사파리 폴더만 허용한 것을 전체 권한으로 보지 않는다.
    @Test func folderGrantIsNotFullAccess() {
        #expect(!granted([.denied], [.opened], folders: true))
        #expect(granted([.denied], [.opened], folders: false))
    }

    @Test(arguments: [true, false]) func userFilesDecideWhenSystemFilesAreMissing(folders: Bool) {
        #expect(granted([.missing], [.missing, .opened], folders: folders))
        #expect(!granted([.missing], [.missing, .denied], folders: folders))
        #expect(!granted([.missing], [.missing], folders: folders))
    }

    /// "매번 묻기"로 허용한 폴더를 열면 물을 수 있으니, 이미 정해졌으면 열지 않는다.
    @Test func doesNotTouchUserFilesOnceDecided() {
        for system in [[FullDiskAccessProbe.Outcome.opened], [.denied]] {
            var opened = false
            _ = FullDiskAccessProbe.isGranted(system: system, user: { opened = true; return [] }, allowsFolderGrants: true)
            #expect(!opened)
        }
    }
}

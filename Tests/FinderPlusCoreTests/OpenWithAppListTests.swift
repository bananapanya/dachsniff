import Testing
import Foundation
@testable import FinderPlusCore

@Suite struct OpenWithAppListTests {
    private func app(_ name: String, id: String? = nil, version: String? = nil, in folder: String = "/Applications") -> OpenWithApp {
        OpenWithApp(
            url: URL(fileURLWithPath: "\(folder)/\(name).app", isDirectory: true),
            bundleID: id ?? "com.test.\(name.lowercased())",
            name: name,
            version: version
        )
    }

    private func titles(_ entries: [OpenWithEntry]) -> [String] {
        entries.map(\.title)
    }

    @Test func defaultComesFirstMarkedAndOthersAreSorted() {
        let entries = OpenWithAppList.entries(
            defaultApp: app("Preview"),
            candidates: [app("Xcode"), app("Atom"), app("Preview"), app("Brave")]
        )
        #expect(titles(entries) == ["Preview (기본)", "Atom", "Brave", "Xcode"])
        #expect(entries.map(\.isDefault) == [true, false, false, false])
    }

    @Test func worksWithoutDefault() {
        let entries = OpenWithAppList.entries(defaultApp: nil, candidates: [app("B"), app("A")])
        #expect(titles(entries) == ["A", "B"])
    }

    @Test func dedupesByBundleID() {
        let first = app("Code", id: "com.microsoft.VSCode", in: "/Applications")
        let second = app("Code", id: "com.MICROSOFT.vscode", in: "/Users/me/Applications")
        let entries = OpenWithAppList.entries(defaultApp: nil, candidates: [first, second, app("Other")])
        #expect(titles(entries) == ["Code", "Other"])
        #expect(entries[0].app == first)
    }

    @Test func dedupesAppsWithoutBundleIDByPath() {
        let one = OpenWithApp(url: URL(fileURLWithPath: "/Apps/X.app"), bundleID: nil, name: "X", version: nil)
        let entries = OpenWithAppList.entries(defaultApp: nil, candidates: [one, one])
        #expect(entries.count == 1)
    }

    @Test func defaultAppIsNotRepeatedAmongCandidates() {
        let entries = OpenWithAppList.entries(defaultApp: app("Preview"), candidates: [app("Preview"), app("Pages")])
        #expect(titles(entries) == ["Preview (기본)", "Pages"])
    }

    @Test func sameNameDifferentBundleShowsVersion() {
        let entries = OpenWithAppList.entries(
            defaultApp: nil,
            candidates: [
                app("Xcode", id: "com.apple.dt.Xcode", version: "15.4"),
                app("Xcode", id: "com.apple.dt.Xcode.beta", version: "16.0"),
                app("Pages"),
            ]
        )
        #expect(titles(entries) == ["Pages", "Xcode (15.4)", "Xcode (16.0)"])
    }

    @Test func sameNameDefaultShowsVersionThenDefaultMarker() {
        let entries = OpenWithAppList.entries(
            defaultApp: app("Xcode", id: "a", version: "15.4"),
            candidates: [app("Xcode", id: "b", version: "16.0")]
        )
        #expect(titles(entries) == ["Xcode (15.4) (기본)", "Xcode (16.0)"])
    }

    @Test func sameNameWithoutVersionShowsFolder() {
        let entries = OpenWithAppList.entries(
            defaultApp: nil,
            candidates: [app("Tool", id: "a", in: "/Applications"), app("Tool", id: "b", in: "/Applications/Utilities")]
        )
        #expect(titles(entries) == ["Tool (Applications)", "Tool (Utilities)"])
    }

    // MARK: - 여러 파일

    @Test func commonApplicationsIntersectsKeepingFirstOrder() {
        func urls(_ names: [String]) -> [URL] { names.map { URL(fileURLWithPath: "/Applications/\($0).app") } }
        let common = OpenWithAppList.commonApplications([urls(["C", "A", "B"]), urls(["B", "C"]), urls(["C", "B", "Z"])])
        #expect(common.map(\.lastPathComponent) == ["C.app", "B.app"])
        #expect(OpenWithAppList.commonApplications([]).isEmpty)
        #expect(OpenWithAppList.commonApplications([urls(["A", "A"])]).count == 1)
    }

    @Test func commonDefaultNeedsAllFilesToAgree() {
        let preview = URL(fileURLWithPath: "/System/Applications/Preview.app")
        let pages = URL(fileURLWithPath: "/Applications/Pages.app")
        #expect(OpenWithAppList.commonDefault([preview, preview]) == preview)
        #expect(OpenWithAppList.commonDefault([preview, pages]) == nil)
        #expect(OpenWithAppList.commonDefault([preview, nil]) == nil)
        #expect(OpenWithAppList.commonDefault([]) == nil)
    }
}

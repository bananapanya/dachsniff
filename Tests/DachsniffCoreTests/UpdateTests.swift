import Testing
import Foundation
@testable import DachsniffCore

@Suite struct UpdateTests {
    private func version(_ text: String) throws -> AppVersion { try #require(AppVersion(text)) }

    private func json(
        version: String = "0.3.0", url: String = "https://example.com/Dachsniff-0.3.0.zip",
        sha256: String = String(repeating: "a1", count: 32), minimum: String? = nil
    ) -> Data {
        let minimum = minimum.map { #", "minimumSystemVersion": "\#($0)""# } ?? ""
        return Data(#"{"version": "\#(version)", "url": "\#(url)", "sha256": "\#(sha256)"\#(minimum)}"#.utf8)
    }

    @Test func comparesVersionsByNumber() throws {
        #expect(try version("0.2.1") < version("0.10.0"))
        #expect(try version("0.9.9") < version("1"))
        #expect(try version("1.2") == version("1.2.0"))
        #expect(try !(version("1.2.0") < version("1.2")))
        #expect(try version("1.2") < version("1.2.1"))
    }

    @Test(arguments: ["", "1.", ".1", "v1.0", "1.0-beta", "-1.0", "1.0 "])
    func rejectsOddVersions(_ text: String) {
        #expect(AppVersion(text) == nil)
    }

    @Test func readsManifest() throws {
        let manifest = try UpdateManifest.decode(json(minimum: "13.0"))
        #expect(manifest.version == "0.3.0")
        #expect(manifest.minimumSystemVersion == "13.0")
    }

    @Test func rejectsMalformedManifest() {
        for data in [Data("{}".utf8), json(version: "latest"), json(sha256: "abc"), json(sha256: String(repeating: "z", count: 64)), json(minimum: "x")] {
            #expect(throws: UpdateManifest.Failure.malformed) { try UpdateManifest.decode(data) }
        }
    }

    @Test func downloadsOnlyOverHTTPS() throws {
        for url in ["http://example.com/a.zip", "file:///tmp/a.zip"] {
            #expect(throws: UpdateManifest.Failure.insecureURL) { try UpdateManifest.decode(json(url: url)) }
        }
        _ = try UpdateManifest.decode(json(url: "file:///tmp/a.zip"), allowsFileURL: true)
        #expect(throws: UpdateManifest.Failure.insecureURL) {
            try UpdateManifest.decode(json(url: "http://example.com/a.zip"), allowsFileURL: true)
        }
    }

    @Test func offersOnlyNewerAndSupportedVersions() throws {
        let manifest = try UpdateManifest.decode(json(version: "0.3.0", minimum: "14.0"))
        #expect(try manifest.isUpdate(for: version("0.2.1"), system: version("14.0.0")))
        #expect(try !manifest.isUpdate(for: version("0.3.0"), system: version("14.0")))
        #expect(try !manifest.isUpdate(for: version("0.4.0"), system: version("14.0")))
        #expect(try !manifest.isUpdate(for: version("0.2.1"), system: version("13.6.1")))
    }

    @Test func checksOncePerDay() {
        let now = Date()
        #expect(UpdateSchedule.isDue(lastCheck: nil, now: now))
        #expect(!UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(-24 * 3600), now: now))
        #expect(UpdateSchedule.isDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }
}

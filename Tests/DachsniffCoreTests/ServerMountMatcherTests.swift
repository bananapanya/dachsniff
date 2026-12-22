import Testing
import Foundation
@testable import DachsniffCore

@Suite struct ServerMountMatcherTests {
    private func address(_ text: String) throws -> ServerAddress {
        try ServerAddress(parsing: text)
    }

    @Test func unknownRemountURLIsTreatedAsMatch() throws {
        #expect(ServerMountMatcher.matches(try address("smb://nas/share"), remountURL: nil))
    }

    @Test func matchesSameHostAndShareIgnoringCase() throws {
        let requested = try address("smb://nas.local/Photos")
        #expect(ServerMountMatcher.matches(requested, remountURL: URL(string: "smb://kim@NAS.local/photos")))
        #expect(!ServerMountMatcher.matches(requested, remountURL: URL(string: "smb://nas.local/Music")))
        #expect(!ServerMountMatcher.matches(requested, remountURL: URL(string: "smb://other.local/Photos")))
    }

    @Test func serverWithoutShareMatchesAnyShareOfSameHost() throws {
        let requested = try address("smb://nas")
        #expect(ServerMountMatcher.matches(requested, remountURL: URL(string: "smb://nas/Anything")))
    }

    @Test func shortNameMatchesLocalName() throws {
        #expect(ServerMountMatcher.matches(try address("smb://nas/x"), remountURL: URL(string: "smb://nas.local/x")))
    }

    @Test func sameNameInAnotherDomainIsAnotherServer() throws {
        let requested = try address("smb://nas.office.com/data")
        #expect(!ServerMountMatcher.isAlreadyMounted(requested, remountURL: URL(string: "smb://nas.home.arpa/data")))
        #expect(ServerMountMatcher.isAlreadyMounted(requested, remountURL: URL(string: "smb://nas.office.com/data")))
        // 도메인을 모르는 이름(짧은 이름, Bonjour)은 같은 서버일 수 있다.
        for host in ["nas", "nas.local", "NAS._smb._tcp.local"] {
            #expect(ServerMountMatcher.isAlreadyMounted(requested, remountURL: URL(string: "smb://\(host)/data")), "\(host)")
        }
    }

    @Test func ipAddressMustBeIdentical() throws {
        let requested = try address("smb://192.168.0.5/x")
        #expect(ServerMountMatcher.matches(requested, remountURL: URL(string: "smb://192.168.0.5/x")))
        #expect(!ServerMountMatcher.matches(requested, remountURL: URL(string: "smb://192.168.0.6/x")))
        #expect(!ServerMountMatcher.matches(requested, remountURL: URL(string: "smb://192.local/x")))
    }

    @Test func differentProtocolDoesNotMatch() throws {
        #expect(!ServerMountMatcher.matches(try address("afp://nas/x"), remountURL: URL(string: "smb://nas/x")))
    }

    @Test func decodesKoreanShareNames() throws {
        let requested = try address("smb://nas/내 공유")
        let remount = URL(string: "smb://nas/%EB%82%B4%20%EA%B3%B5%EC%9C%A0")
        #expect(ServerMountMatcher.matches(requested, remountURL: remount))
        #expect(ServerMountMatcher.isAlreadyMounted(requested, remountURL: remount))
    }

    @Test func alreadyMountedNeedsShareInRequestAndRemountURL() throws {
        let remount = URL(string: "smb://nas/Photos")
        #expect(ServerMountMatcher.isAlreadyMounted(try address("smb://nas/Photos"), remountURL: remount))
        #expect(!ServerMountMatcher.isAlreadyMounted(try address("smb://nas"), remountURL: remount))
        #expect(!ServerMountMatcher.isAlreadyMounted(try address("smb://nas/Music"), remountURL: remount))
        #expect(!ServerMountMatcher.isAlreadyMounted(try address("smb://nas/Photos"), remountURL: nil))
        #expect(!ServerMountMatcher.isAlreadyMounted(try address("smb://nas/Photos"), remountURL: URL(string: "smb://nas")))
    }
}

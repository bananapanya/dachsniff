import Testing
import Foundation
@testable import DachsniffCore

@Suite struct ServerAddressTests {
    private func parse(_ text: String) throws -> ServerAddress {
        try ServerAddress(parsing: text)
    }

    // MARK: - 프로토콜

    @Test(arguments: ["smb", "afp", "nfs", "ftp", "vnc"])
    func acceptsSupportedSchemes(scheme: String) throws {
        let address = try parse("\(scheme)://server.local/share")
        #expect(address.scheme.rawValue == scheme)
        #expect(address.host == "server.local")
        #expect(address.path == "share")
    }

    @Test func lowercasesSchemeAndHost() throws {
        let address = try parse("SMB://NAS.Local/Share")
        #expect(address.url.absoluteString == "smb://nas.local/Share")
    }

    @Test func missingSchemeMeansSmb() throws {
        #expect(try parse("nas/share").url.absoluteString == "smb://nas/share")
        #expect(try parse("nas").scheme == .smb)
        #expect(try parse("admin@nas").user == "admin")
        #expect(try parse("nas:8445").port == 8445)
    }

    @Test func rejectsUnsupportedScheme() {
        #expect(throws: ServerAddress.ParseError.unsupportedScheme("https")) { try parse("https://example.com") }
        #expect(throws: ServerAddress.ParseError.unsupportedScheme("file")) { try parse("file:///tmp") }
    }

    @Test func onlyVncDoesNotMountVolume() {
        #expect(ServerAddress.Scheme.vnc.mountsVolume == false)
        #expect(ServerAddress.Scheme.smb.mountsVolume)
    }

    // MARK: - 호스트와 포트

    @Test func rejectsEmptyAndMissingHost() {
        #expect(throws: ServerAddress.ParseError.empty) { try parse("   ") }
        #expect(throws: ServerAddress.ParseError.missingHost) { try parse("smb://") }
        #expect(throws: ServerAddress.ParseError.missingHost) { try parse("smb:///share") }
        #expect(throws: ServerAddress.ParseError.missingHost) { try parse("smb://user@/share") }
    }

    @Test func rejectsGarbageWithoutScheme() {
        #expect(throws: ServerAddress.ParseError.invalid) { try parse("foo:bar") }
    }

    @Test func parsesAndValidatesPort() throws {
        let address = try parse("afp://nas:548/data")
        #expect(address.port == 548)
        #expect(address.url.absoluteString == "afp://nas:548/data")
        #expect(throws: ServerAddress.ParseError.invalidPort) { try parse("smb://nas:0") }
        #expect(throws: ServerAddress.ParseError.invalidPort) { try parse("smb://nas:70000") }
        #expect(throws: ServerAddress.ParseError.invalidPort) { try parse("smb://nas:abc") }
    }

    @Test func parsesIPv6() throws {
        let address = try parse("smb://[fe80::1]:445/share")
        #expect(address.host == "fe80::1")
        #expect(address.port == 445)
        #expect(address.url.absoluteString == "smb://[fe80::1]:445/share")
    }

    // MARK: - 경로와 인코딩

    @Test func encodesKoreanAndSpacesInPath() throws {
        let address = try parse("smb://nas/내 공유 폴더")
        #expect(address.path == "내 공유 폴더")
        #expect(address.url.absoluteString == "smb://nas/%EB%82%B4%20%EA%B3%B5%EC%9C%A0%20%ED%8F%B4%EB%8D%94")
    }

    @Test func doesNotDoubleEncodeEncodedPath() throws {
        let address = try parse("smb://nas/my%20share")
        #expect(address.path == "my share")
        #expect(address.url.absoluteString == "smb://nas/my%20share")
    }

    @Test func trimsWhitespaceAndSlashes() throws {
        let address = try parse("  smb://nas/share/  \n")
        #expect(address.path == "share")
        #expect(try parse("smb://nas/").path == "")
        #expect(try parse("smb://nas/").url.absoluteString == "smb://nas")
    }

    // MARK: - 계정

    @Test func keepsUserButDropsPasswordFromStorableString() throws {
        let address = try parse("smb://kim:s3cret@nas/share")
        #expect(address.user == "kim")
        #expect(address.password == "s3cret")
        #expect(address.url.absoluteString == "smb://kim:s3cret@nas/share")
        #expect(address.storableString == "smb://kim@nas/share")
    }

    @Test func passwordMayContainSlash() throws {
        let address = try parse("smb://kim:pa/ss@nas/share")
        #expect(address.password == "pa/ss")
        #expect(address.host == "nas")
        #expect(address.path == "share")
    }

    /// 폴더 이름의 `@` 뒤를 서버로 보면 비밀번호가 다른 서버로 간다.
    @Test(arguments: [
        ("smb://nas/Team@Work", "nas", "Team@Work"),
        ("smb://kim:secret@nas/Team@Work", "nas", "Team@Work"),
        ("smb://kim:pa/ss@nas/Team@Work", "nas", "Team@Work"),
        ("smb://nas:445/Team@Work", "nas", "Team@Work"),
        ("smb://nas:/Team@Work", "nas", "Team@Work"),
        ("smb://nas/a#b?c@d", "nas", "a#b?c@d"),
        ("smb://[fe80::1]/Team@Work", "fe80::1", "Team@Work"),
        ("smb://kim@[fe80::1]/Team@Work", "fe80::1", "Team@Work"),
        ("smb://kim:secret@[fe80::1]:445/Team@Work", "fe80::1", "Team@Work"),
        ("nas/Team@Work", "nas", "Team@Work"),
        ("smb://nas/Team%40Work/a@b", "nas", "Team@Work/a@b"),
    ])
    func atSignInPathIsNotUserInfo(_ input: String, host: String, path: String) throws {
        let address = try parse(input)
        #expect(address.host == host)
        #expect(address.path == path)
        #expect(address.user == (input.contains("kim") ? "kim" : nil))
        let again = try parse(address.storableString)
        #expect(again.host == host && again.path == path)
    }

    /// 비밀번호를 경로로 보면 엉뚱한 호스트로 가고, 최근 서버 목록에 비밀번호가 남는다.
    @Test(arguments: ["#abc", "?abc", "2024#x", "2024?x/y", "ab#c", "a/b#c", "a#b@c", "1#2/3@4"])
    func passwordMayContainAnything(password: String) throws {
        for scheme in ["smb", "vnc"] {
            let address = try parse("\(scheme)://kim:\(password)@nas:445/Team@Work")
            #expect(address.user == "kim" && address.password == password)
            #expect(address.host == "nas" && address.port == 445 && address.path == "Team@Work")
            #expect(address.storableString == "\(scheme)://kim@nas:445/Team@Work")
            #expect(try parse(address.url.absoluteString) == address)
        }
    }

    /// 이름이 메일 주소면 그 `@` 뒤를 서버로 보기 쉽다.
    @Test(arguments: ["#pw", "?pw", "p#w", "12#w", "p?w/x", "pa/ss", "p@#w", "a#b@c"])
    func userMayBeAnEmailAddress(password: String) throws {
        for scheme in ["smb", "vnc"] {
            let address = try parse("\(scheme)://kim@corp.com:\(password)@nas:445/Team@Work")
            #expect(address.user == "kim@corp.com" && address.password == password)
            #expect(address.host == "nas" && address.port == 445 && address.path == "Team@Work")
            #expect(try parse(address.url.absoluteString) == address)
        }
        #expect(try parse("smb://kim@corp.com@nas/Team@Work").user == "kim@corp.com")
        #expect(try parse("smb://kim:p@#w@nas").password == "p@#w")
        // 포트를 잘못 적었다고 폴더 이름 뒤를 서버로 보고 비밀번호를 보내지 않는다.
        #expect(throws: ServerAddress.ParseError.invalidPort) { try parse("smb://kim:secret@nas:44s/Team@Work") }
    }

    @Test(arguments: ["kim#a", "kim?a", "a/b", "회사\\kim"])
    func userMayContainAnything(user: String) throws {
        var allowed = CharacterSet.urlUserAllowed
        allowed.remove(charactersIn: "/")
        let encoded = try #require(user.addingPercentEncoding(withAllowedCharacters: allowed))
        let address = try parse("smb://\(encoded)@nas/share")
        #expect(address.user == user && address.host == "nas")
        #expect(try parse(address.storableString) == address)
    }

    /// 0.4.3까지는 이름의 `#`를 그대로 저장했다.
    @Test func readsUnescapedUserFromOlderList() throws {
        let address = try parse("smb://kim#a@nas/share")
        #expect(address.user == "kim#a" && address.host == "nas" && address.path == "share")
    }

    @Test func storableStringKeepsKoreanReadableAndRoundTrips() throws {
        let address = try parse("smb://kim:pw@NAS:8445/내 공유/하위 100%?#")
        #expect(address.storableString == "smb://kim@nas:8445/내 공유/하위 100%25%3F%23")
        let again = try parse(address.storableString)
        #expect(again.path == address.path)
        #expect(again.host == "nas")
        #expect(again.port == 8445)
        #expect(again.user == "kim")
        #expect(again.storableString == address.storableString)
        #expect(try parse("smb://[fe80::1]:445/s").storableString == "smb://[fe80::1]:445/s")
    }

    @Test func messagesAreInKorean() {
        #expect(ServerAddress.ParseError.empty.message.contains("입력"))
        #expect(ServerAddress.ParseError.unsupportedScheme("http").message.contains("smb://"))
    }
}

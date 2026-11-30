import Foundation

/// "서버에 연결" 대화상자에 입력한 주소를 검증하고 표준 형태로 바꾼다.
///
/// - 프로토콜은 `smb`, `afp`, `nfs`, `ftp`, `vnc`만 받는다. 프로토콜을 생략하면 `smb`로 본다.
/// - 프로토콜과 호스트는 소문자로 맞추고, 경로의 한글·공백은 퍼센트 인코딩한다(이미 인코딩된 것은 그대로 둔다).
/// - 비밀번호는 `url`에는 남기되 `storableString`(최근 서버 목록에 저장하는 문자열)에는 넣지 않는다.
public struct ServerAddress: Equatable, Sendable {
    public enum Scheme: String, CaseIterable, Sendable {
        case smb, afp, nfs, ftp, vnc

        /// 볼륨으로 마운트되는 프로토콜인지. `vnc`는 화면 공유 앱을 열 뿐 볼륨이 생기지 않는다.
        public var mountsVolume: Bool { self != .vnc }
    }

    public enum ParseError: Error, Equatable, Sendable {
        case empty
        case unsupportedScheme(String)
        case missingHost
        case invalidPort
        case invalid

        /// 사용자에게 보이는 설명.
        public var message: String {
            switch self {
            case .empty:
                return "서버 주소를 입력하세요."
            case .unsupportedScheme(let scheme):
                let supported = Scheme.allCases.map { "\($0.rawValue)://" }.joined(separator: ", ")
                return "\"\(scheme)://\"는 지원하지 않는 프로토콜입니다. \(supported) 중 하나를 쓰세요."
            case .missingHost:
                return "서버 이름이나 IP 주소가 없습니다. 예: smb://server/공유폴더"
            case .invalidPort:
                return "포트 번호는 1~65535 사이여야 합니다."
            case .invalid:
                return "올바른 서버 주소가 아닙니다. 예: smb://server/공유폴더"
            }
        }
    }

    public let scheme: Scheme
    /// 소문자 호스트. IPv6는 대괄호 없이 담는다.
    public let host: String
    public let port: Int?
    public let user: String?
    /// 입력에 있던 비밀번호. 저장하지 않는다.
    public let password: String?
    /// 앞뒤 `/`를 뺀 퍼센트 디코딩된 경로(공유 폴더 이름 등). 없으면 빈 문자열.
    public let path: String

    /// 표준 형태의 URL(비밀번호 포함). `NSWorkspace.open`에 넘긴다.
    public var url: URL {
        makeURL(includingPassword: true)
    }

    /// 최근 서버 목록에 저장하고 보여 주는 문자열. 비밀번호는 빼고, 경로는 사람이 읽을 수 있게 한글·공백을 그대로 둔다
    /// (다시 `init(parsing:)`에 넣으면 같은 주소가 된다).
    public var storableString: String {
        var text = "\(scheme.rawValue)://"
        if let user { text += Self.escapeUserInfo(user) + "@" }
        text += host.contains(":") ? "[\(host)]" : host
        if let port { text += ":\(port)" }
        if !path.isEmpty {
            // 파싱을 깨는 문자(`%`, `?`, `#`)만 인코딩한다.
            text += "/" + path.replacingOccurrences(of: "%", with: "%25")
                .replacingOccurrences(of: "?", with: "%3F")
                .replacingOccurrences(of: "#", with: "%23")
        }
        return text
    }

    public init(parsing input: String) throws {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ParseError.empty }

        var rest = Substring(text)
        let scheme: Scheme
        if let range = text.range(of: "://") {
            let name = text[..<range.lowerBound].lowercased()
            guard let known = Scheme(rawValue: name) else { throw ParseError.unsupportedScheme(name) }
            scheme = known
            rest = text[range.upperBound...]
        } else {
            // 프로토콜 없이 `server/share`, `user@server`, `server:445`만 smb로 받는다.
            guard !text.contains(":") || text.contains("@") || Self.looksLikeHostWithPort(text) else {
                throw ParseError.invalid
            }
            scheme = .smb
        }

        // 권한부(user:password@host:port)와 경로를 나눈다. 비밀번호에 `/`가 있어도 마지막 `@`까지는 권한부로 본다.
        let authorityEnd = Self.authorityEnd(in: rest)
        let authority = rest[..<authorityEnd]
        let rawPath = rest[authorityEnd...]

        var hostPart = authority
        var user: String?
        var password: String?
        if let at = authority.lastIndex(of: "@") {
            hostPart = authority[authority.index(after: at)...]
            let pair = authority[..<at].split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            user = Self.nonEmpty(Self.decode(pair[0]))
            if pair.count > 1 { password = Self.nonEmpty(Self.decode(pair[1])) }
        }

        let (host, port) = try Self.splitHostAndPort(hostPart)
        guard !host.isEmpty else { throw ParseError.missingHost }
        guard host.allSatisfy({ !$0.isWhitespace && !"/?#\\@".contains($0) }) else { throw ParseError.invalid }

        self.scheme = scheme
        self.host = host.lowercased()
        self.port = port
        self.user = user
        self.password = password
        self.path = Self.decode(rawPath).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    // MARK: - URL 만들기

    private func makeURL(includingPassword: Bool) -> URL {
        var components = URLComponents()
        components.scheme = scheme.rawValue
        components.user = user
        components.password = includingPassword ? password : nil
        components.host = host.contains(":") ? "[\(host)]" : host
        components.port = port
        if !path.isEmpty { components.path = "/" + path }
        return components.url ?? URL(string: "\(scheme.rawValue)://localhost")!
    }

    // MARK: - 분해

    private static func looksLikeHostWithPort(_ text: String) -> Bool {
        let hostAndPort = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)[0]
        guard let colon = hostAndPort.lastIndex(of: ":") else { return false }
        return Int(hostAndPort[hostAndPort.index(after: colon)...]) != nil
    }

    private static func authorityEnd(in text: Substring) -> Substring.Index {
        let searchStart = text.lastIndex(of: "@").map { text.index(after: $0) } ?? text.startIndex
        return text[searchStart...].firstIndex { $0 == "/" || $0 == "?" || $0 == "#" } ?? text.endIndex
    }

    private static func splitHostAndPort(_ text: Substring) throws -> (String, Int?) {
        if text.hasPrefix("[") {
            // IPv6: [::1]:445
            guard let close = text.firstIndex(of: "]") else { throw ParseError.invalid }
            let host = String(text[text.index(after: text.startIndex)..<close])
            let tail = text[text.index(after: close)...]
            if tail.isEmpty { return (host, nil) }
            guard tail.hasPrefix(":") else { throw ParseError.invalid }
            return (host, try port(from: tail.dropFirst()))
        }
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return (String(parts.first ?? ""), nil) }
        return (String(parts[0]), try port(from: parts[1]))
    }

    private static func port(from text: Substring) throws -> Int? {
        if text.isEmpty { return nil }
        guard let value = Int(text), (1...65535).contains(value) else { throw ParseError.invalidPort }
        return value
    }

    private static func decode(_ text: Substring) -> String {
        let string = String(text)
        return string.removingPercentEncoding ?? string
    }

    private static func escapeUserInfo(_ text: String) -> String {
        text.replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: "@", with: "%40")
            .replacingOccurrences(of: ":", with: "%3A")
            .replacingOccurrences(of: "/", with: "%2F")
    }

    private static func nonEmpty(_ text: String) -> String? {
        text.isEmpty ? nil : text
    }
}

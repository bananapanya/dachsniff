import Foundation

/// 마운트된 볼륨이 사용자가 연결하려던 서버 주소의 것인지 가린다.
///
/// 마운트 알림에는 "어느 주소로 요청한 마운트인지"가 없다. 볼륨의 `volumeURLForRemounting`
/// (예: `smb://user@nas.local/공유`)과 요청 주소를 비교해 추정한다.
public enum ServerMountMatcher {
    /// 새로 마운트된 볼륨이 이 요청의 결과로 보이는지.
    /// 다시 마운트할 주소를 알 수 없으면(nil) 구별할 수 없으므로 true로 본다.
    public static func matches(_ address: ServerAddress, remountURL: URL?) -> Bool {
        guard let remountURL else { return true }
        return isSameServer(address, remountURL) && isSameShare(address, remountURL)
    }

    /// 이미 마운트된 같은 공유 폴더인지. 주소에 공유 폴더가 없거나 다시 마운트할 주소가 없으면 false
    /// (그 서버의 다른 공유가 마운트돼 있어도 새 연결을 막으면 안 된다).
    public static func isAlreadyMounted(_ address: ServerAddress, remountURL: URL?) -> Bool {
        guard let remountURL, !address.path.isEmpty else { return false }
        return isSameServer(address, remountURL) && isSameShare(address, remountURL)
            && firstComponent(of: remountURL.path) != nil
    }

    // MARK: - 비교

    private static func isSameServer(_ address: ServerAddress, _ remountURL: URL) -> Bool {
        if let scheme = remountURL.scheme?.lowercased(), !scheme.isEmpty, scheme != address.scheme.rawValue {
            return false
        }
        guard let host = remountURL.host?.lowercased(), !host.isEmpty else { return true }
        return hostsMatch(address.host, host)
    }

    /// 주소에 공유 폴더가 있으면 첫 경로 요소가 같아야 한다(대소문자 무시).
    private static func isSameShare(_ address: ServerAddress, _ remountURL: URL) -> Bool {
        guard let wanted = firstComponent(of: address.path) else { return true }
        guard let actual = firstComponent(of: remountURL.path) else { return true }
        return wanted.caseInsensitiveCompare(actual) == .orderedSame
    }

    /// `nas`와 `nas.local`처럼 이름 표기가 다른 같은 서버를 같게 본다. IP 주소는 완전히 같아야 하고,
    /// 도메인까지 적은 이름은 도메인도 같아야 한다(`nas.home.arpa`와 `nas.office.com`은 다른 서버다).
    static func hostsMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = lhs.lowercased(), b = rhs.lowercased()
        if a == b { return true }
        if isIPAddress(a) || isIPAddress(b) { return false }
        let (first, second) = (nameAndDomain(a), nameAndDomain(b))
        guard first.name == second.name else { return false }
        return first.domain == nil || second.domain == nil || first.domain == second.domain
    }

    /// 도메인이 없거나 Bonjour 이름(`nas.local`, `NAS._smb._tcp.local`)이면 domain은 nil.
    private static func nameAndDomain(_ host: String) -> (name: Substring, domain: Substring?) {
        let parts = host.split(separator: ".", maxSplits: 1)
        guard let name = parts.first else { return ("", nil) }
        guard parts.count == 2, parts[1] != "local", !parts[1].hasSuffix("._tcp.local") else { return (name, nil) }
        return (name, parts[1])
    }

    private static func isIPAddress(_ host: String) -> Bool {
        if host.contains(":") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { Int($0) != nil }
    }

    private static func firstComponent(of path: String) -> String? {
        let decoded = path.removingPercentEncoding ?? path
        return decoded.split(separator: "/").first.map(String.init)
    }
}

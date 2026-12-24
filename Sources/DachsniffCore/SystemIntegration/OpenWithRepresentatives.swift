import Foundation

/// 고른 파일에서 종류(UTI)마다 하나씩만 남긴다. 앱 조회는 종류마다 한 번이면 된다.
///
/// 종류를 묻는 일도 파일마다 20µs쯤 걸려 1만 개면 메뉴가 늦게 열린다. 그래서 종류가 같을 수밖에 없는 파일은 먼저 묶고,
/// 묶음의 첫 파일만 묻는다.
public enum OpenWithRepresentatives {
    /// - Parameter type: 파일의 종류를 알아낸다(느리다). 폴더 여부처럼 가려야 할 것이 있으면 값에 넣는다.
    public static func select(from urls: [URL], type: (URL) -> String) -> [URL] {
        var seenGroups = Set<Group>()
        var seenTypes = Set<String>()
        return urls.filter { url in
            if let group = group(of: url), !seenGroups.insert(group).inserted { return false }
            return seenTypes.insert(type(url)).inserted
        }
    }

    /// 같으면 종류도 같다.
    enum Group: Hashable {
        case symlink
        case file(fileExtension: String, isAlias: Bool)
    }

    /// 겉만 보고 종류를 묶을 수 없으면 nil. 확장자가 없는 파일은 실행 권한이나 옛 형식 코드로, 폴더는 패키지인지에 따라
    /// 종류가 달라진다. 속성을 읽지 못한 파일도 nil이다.
    static func group(of url: URL) -> Group? {
        guard let attributes = attributes(of: url) else { return nil }
        switch attributes.objectType {
        case VLNK.rawValue:
            return .symlink
        case VREG.rawValue:
            let fileExtension = url.pathExtension.lowercased()
            guard !fileExtension.isEmpty else { return nil }
            return .file(fileExtension: fileExtension, isAlias: attributes.isAlias)
        default:
            return nil
        }
    }

    private static func attributes(of url: URL) -> (objectType: UInt32, isAlias: Bool)? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_OBJTYPE) | attrgroup_t(ATTR_CMN_FNDRINFO)
        // 전체 길이(4바이트), 항목 종류(4바이트), Finder 정보(32바이트).
        return withUnsafeTemporaryAllocation(byteCount: 40, alignment: 4) { reply in
            let read = url.withUnsafeFileSystemRepresentation { path in
                path.map { getattrlist($0, &request, reply.baseAddress!, reply.count, UInt32(FSOPT_NOFOLLOW)) }
            }
            guard read == 0, reply.load(as: UInt32.self) == 40 else { return nil }
            // Finder 정보의 9번째 바이트부터 플래그가 빅 엔디언으로 온다. 맨 위 비트가 가상본(kIsAlias)이다.
            return (reply.load(fromByteOffset: 4, as: UInt32.self), reply[16] & 0x80 != 0)
        }
    }
}

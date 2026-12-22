import Foundation

extension FileOperation {
    /// 펼친 목록에서 폴더와 그 안의 항목을 함께 골랐으면 폴더만 남긴다. 안쪽 항목은 폴더를 따라간다.
    /// 그대로 두면 복사는 같은 파일을 두 번 만들고, 이동과 휴지통은 이미 옮겨진 항목을 찾지 못해 실패한다.
    /// 항목마다 제자리에서 하는 작업(복제, 가상본, 이름 변경)은 그대로다.
    var withoutNestedSources: FileOperation {
        switch self {
        case .copy(let urls, let folder): return .copy(Self.outermost(urls), to: folder)
        case .move(let urls, let folder): return .move(Self.outermost(urls), to: folder)
        case .group(let urls, let folder, let name): return .group(Self.outermost(urls), in: folder, name: name)
        case .compress(let urls): return .compress(Self.outermost(urls))
        case .moveToTrash(let urls): return .moveToTrash(Self.outermost(urls))
        default: return self
        }
    }

    private static func outermost(_ urls: [URL]) -> [URL] {
        guard urls.count > 1 else { return urls }
        let chosen = Set(urls.map(ItemListDiff.key))
        // 고른 항목은 대부분 같은 폴더에 있으므로 폴더마다 한 번만 거슬러 올라간다.
        var known: [String: Bool] = ["/": chosen.contains("/")]
        func isInsideChosen(_ folder: String) -> Bool {
            if let answer = known[folder] { return answer }
            // 심볼릭 링크를 옮기거나 복사하면 링크만 간다. 그 안의 항목은 따라가지 않는다.
            let answer = chosen.contains(folder) && !FileSystemPrimitives.isSymbolicLink(URL(fileURLWithPath: folder))
                || isInsideChosen((folder as NSString).deletingLastPathComponent)
            known[folder] = answer
            return answer
        }
        return urls.filter { !isInsideChosen((ItemListDiff.key(for: $0) as NSString).deletingLastPathComponent) }
    }
}

import Foundation

// MARK: - 항목 한 쌍의 판정

extension FolderCompareRun {
    enum Verdict {
        case same
        /// 둘 다 폴더라 안을 봐야 한다.
        case folders
        case different(FolderCompareRow.Status)
    }

    func verdict(_ items: BothSides<DirectoryListing.Item>, _ paths: BothSides<String>) -> Verdict {
        let kinds = items.map(SeenItem.Kind.init)
        guard kinds.left == kinds.right else { return .different(.kindsDiffer) }
        switch kinds.left {
        case .folder:
            return .folders
        case .link:
            let targets = BothSides(left: linkTarget(paths.left, .left), right: linkTarget(paths.right, .right))
            return targets.left == targets.right ? .same : .different(.contentsDiffer)
        case .file:
            if items.left.size != items.right.size { return .different(.contentsDiffer) }
            if abs(items.left.modified - items.right.modified) <= rules.dateTolerance { return .same }
            guard items.left.size == 0 else { return .different(.datesDiffer) }
            // 옛 글꼴이나 폴더 아이콘처럼 내용이 모두 리소스 포크에 있으면 크기가 0으로 나온다.
            return resourceForkSize(paths.left, .left) == resourceForkSize(paths.right, .right) ? .same : .different(.contentsDiffer)
        }
    }

    private func resourceForkSize(_ path: String, _ side: FolderCompareSide) -> Int {
        max(0, getxattr(absolute(path, side), XATTR_RESOURCEFORK_NAME, nil, 0, 0, XATTR_NOFOLLOW))
    }

    func linkTarget(_ path: String, _ side: FolderCompareSide) -> String? {
        try? FileManager().destinationOfSymbolicLink(atPath: absolute(path, side))
    }

    /// 이름에 확장자가 있는 폴더만 묻는다. 폴더마다 물으면 느리다.
    func isPackage(_ path: String) -> Bool {
        let name = CanonicalPath.lastComponent(of: path)
        guard name.dropFirst().contains("."), !name.hasSuffix(".") else { return false }
        return FileSystemPrimitives.isPackage(URL(fileURLWithPath: absolute(path, .left), isDirectory: true))
    }

    /// 복사할 내용이 없는 소켓과 파이프. 목록에는 빈 파일처럼 나온다.
    func isSpecial(_ item: DirectoryListing.Item, _ path: String, _ side: FolderCompareSide) -> Bool {
        guard item.size == 0, SeenItem.Kind(item) == .file else { return false }
        return !FileSystemPrimitives.isRegularFile(URL(fileURLWithPath: absolute(path, side)))
    }
}

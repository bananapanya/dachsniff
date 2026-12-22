import Foundation

// MARK: - 항목 한 쌍의 판정

extension FolderCompareRun {
    enum Verdict {
        case same
        /// 크기와 수정일이 같다. 내용까지 비교하기로 했으므로 읽어 봐야 한다.
        case unchecked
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
            if abs(items.left.modified - items.right.modified) <= rules.dateTolerance {
                return rules.checksContents && items.left.size > 0 ? .unchecked : .same
            }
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

// MARK: - 읽은 폴더와 짝짓기

extension FolderCompareRun {
    /// 한쪽에서 읽은 폴더 한 단계.
    struct Contents {
        let path: String
        let names: [String]
        let items: [DirectoryListing.Item]
        /// 비교할 항목의 위치.
        let compared: [Int]
        /// 비교하지 않는 항목의 위치.
        let ignored: [Int]

        func childPath(_ index: Int) -> String { path.isEmpty ? names[index] : path + "/" + names[index] }
    }

    func match(_ contents: BothSides<Contents>) -> FolderCompareNames.Matches {
        var matches = FolderCompareNames.match(
            contents.map { folder in folder.compared.map { folder.names[$0] } }, ignoringCase: rules.ignoresCase)
        // 거른 목록에서의 위치를 폴더에서의 위치로 바꾼다.
        matches.pairs = matches.pairs.map {
            BothSides(left: contents.left.compared[$0.left], right: contents.right.compared[$0.right])
        }
        matches.onlyLeft = matches.onlyLeft.map { contents.left.compared[$0] }
        matches.onlyRight = matches.onlyRight.map { contents.right.compared[$0] }
        return matches
    }
}

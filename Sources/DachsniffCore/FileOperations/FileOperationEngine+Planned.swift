import Foundation

/// 놓을 자리를 하나씩 정해 둔 복사(폴더 비교).
extension FileOperationEngine {
    func performPlannedCopies(_ copies: [PlannedCopy]) throws {
        chosenReplacements = ChosenReplacements(copies.filter { $0.replacing != nil }.map(\.destination))
        try forEachItem(copies, url: \.source) { copy in
            try requireExists(copy.source)
            let folder = copy.destination.deletingLastPathComponent()
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw FileOperationError(.notFound, url: folder)
            }
            if FileSystemPrimitives.isSameOrDescendant(folder, of: copy.source) {
                throw FileOperationError(.destinationInsideSource, url: copy.source)
            }
            if try isStillAsCompared(copy) {
                try copyItem(copy.source, to: copy.destination, replacing: copy.destination, expecting: copy.replacing)
                record(.created(copy.destination))
                resultURLs.append(copy.destination)
            } else {
                // 자리가 비었거나, 비교한 뒤 바뀐 항목이 있다. 뒤의 것은 여기서 사용자에게 묻는다.
                chosenReplacements?.remove(copy.destination)
                if let url = try transfer(copy.source, into: folder, mode: .copy, name: copy.destination.lastPathComponent) {
                    resultURLs.append(url)
                }
            }
        }
    }

    /// 대치하기로 한 항목이 비교할 때 그대로 있는지. 원본의 종류가 바뀌었어도 그대로가 아니다.
    private func isStillAsCompared(_ copy: PlannedCopy) throws -> Bool {
        guard let expected = copy.replacing,
              FileSystemPrimitives.isDirectory(copy.source) == (expected.kind == .folder),
              !FileSystemPrimitives.isSameOrDescendant(copy.source, of: copy.destination) else { return false }
        return try ItemSignature.now(at: copy.destination, checkpoint: context.checkpoint) == expected
    }
}

/// 대치하기로 미리 골라 둔 항목들. 휴지통이 없는 위치면 하나씩 묻지 않고 처음 걸렸을 때 한 번에 묻는다.
struct ChosenReplacements {
    private let urls: [URL]
    private var paths: Set<String>
    /// 영구 삭제하고 대치해도 된다고 답했는지.
    var isDeletionAllowed = false

    init(_ urls: [URL]) {
        self.urls = urls
        paths = Set(urls.map(\.path))
    }

    /// 비교한 뒤 바뀌어 따로 물어야 하는 항목.
    mutating func remove(_ url: URL) {
        paths.remove(url.path)
    }

    func contains(_ url: URL) -> Bool {
        paths.contains(url.path)
    }

    var warning: FileOperationWarning {
        .permanentReplacement(urls.filter(contains))
    }
}

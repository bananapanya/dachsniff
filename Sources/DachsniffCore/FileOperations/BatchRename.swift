import Foundation

public struct RenameChange: Equatable {
    public let url: URL
    public let name: String

    public init(url: URL, name: String) {
        self.url = url
        self.name = name
    }
}

/// 미리보기와 실제 작업이 같은 이름을 사용한다. 날짜와 순번은 미리보기 시점에 확정한다.
public struct BatchRename {
    public var find = ""
    public var replacement = ""
    public var prefix = ""
    public var suffix = ""
    public var start: Int?
    public var date: Date?

    public init() {}

    public func preview(_ items: [FileItem]) -> [RenameChange] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let stamp = date.map { "_" + formatter.string(from: $0) } ?? ""
        return items.enumerated().map { index, item in
            let parts = FinderNaming.split(item.url.lastPathComponent, hasExtension: !item.isBrowsable)
            let base = find.isEmpty ? parts.base : parts.base.replacingOccurrences(of: find, with: replacement)
            let number = start.map { String(format: "_%03lld", Int64(max(0, min(999_999_999, $0))) + Int64(index)) } ?? ""
            return RenameChange(url: item.url, name: FinderNaming.join(prefix + base + suffix + stamp + number, parts.ext))
        }
    }
}

extension FileOperationEngine {
    func performBatchRename(_ changes: [RenameChange]) throws {
        let sources = Set(changes.map { ItemListDiff.key(for: $0.url) })
        // 이 작업이 비울 이름. 대소문자만 다른 이름도 같은 자리로 본다.
        let freed = Set(changes.filter { $0.name != $0.url.lastPathComponent }.map { slot($0.url) })
        var targets = Set<String>()
        // 부모를 먼저 바꾸면 자식 경로와 실행 취소 기록을 모두 잃는다.
        for change in changes {
            try context.checkpoint()
            try requireExists(change.url)
            var parent = change.url.deletingLastPathComponent().standardizedFileURL
            while parent.path != "/" {
                guard !sources.contains(ItemListDiff.key(for: parent)) else {
                    throw FileOperationError(.destinationInsideSource, url: change.url)
                }
                parent.deleteLastPathComponent()
            }
            if case .invalid(let problem) = RenameValidator.validate(
                change.name, for: change.url, isFreed: { freed.contains(slot($0)) }
            ) {
                throw FileOperationError(.invalidName(problem), url: change.url)
            }
            let target = change.url.deletingLastPathComponent().appendingPathComponent(change.name)
            guard targets.insert(slot(target)).inserted else {
                throw FileOperationError(.alreadyExists, url: target)
            }
            try AttributeFile.requireReturnable(target)
        }
        try renameInOrder(changes)
    }

    private func slot(_ url: URL) -> String { ItemListDiff.key(for: url).lowercased() }

    /// 다른 항목이 쓰던 이름으로 바꿀 때는 그 항목부터 바꾼다. 서로 맞바꾸면 하나를 잠시 숨김 이름으로 비켜 둔다.
    /// 대상 이름은 모두 다르므로(검사를 마쳤다) 이어지는 줄은 빈 이름에서 끝나거나 처음으로 돌아온다.
    private func renameInOrder(_ changes: [RenameChange]) throws {
        let holders = Dictionary(changes.enumerated().map { (slot($1.url), $0) }, uniquingKeysWith: { first, _ in first })
        var order: [Int] = []
        var visited = Set<Int>()
        // 이 순번을 바꾸기 직전에 비켜 둘 순번.
        var parks: [Int: Int] = [:]
        for start in changes.indices where !visited.contains(start) {
            var chain: [Int] = []
            var next: Int? = start
            while let index = next, visited.insert(index).inserted {
                chain.append(index)
                next = holders[slot(changes[index].url.deletingLastPathComponent().appendingPathComponent(changes[index].name))]
            }
            if next == start, chain.count > 1, let last = chain.last { parks[last] = start }
            order += chain.reversed()
        }

        var parked: [Int: URL] = [:]
        defer {
            // 실패하거나 취소하면 비켜 둔 항목을 제 이름으로 돌린다. 그 이름이 찼으면 보이는 다른 이름으로 둔다.
            for (index, temporary) in parked {
                let original = changes[index].url
                let name = FinderNaming.keepBothName(
                    for: original.lastPathComponent, hasExtension: FinderNaming.hasExtension(temporary),
                    isTaken: FinderNaming.takenChecker(in: original.deletingLastPathComponent()))
                let home = FileSystemPrimitives.exists(original)
                    ? original.deletingLastPathComponent().appendingPathComponent(name) : original
                if (try? FileSystemPrimitives.renameExclusivePreservingLock(temporary, to: home)) != nil {
                    record(.moved(from: temporary, to: home))
                }
            }
        }
        try forEachItem(order, url: { changes[$0].url }) { index in
            if let head = parks[index] {
                let url = changes[head].url
                let temporary = FileSystemPrimitives.temporarySibling(for: url)
                try FileSystemPrimitives.renameExclusivePreservingLock(url, to: temporary)
                record(.moved(from: url, to: temporary))
                parked[head] = temporary
            }
            guard let temporary = parked[index] else {
                return try performRename(changes[index].url, to: changes[index].name)
            }
            let destination = changes[index].url.deletingLastPathComponent().appendingPathComponent(changes[index].name)
            try FileSystemPrimitives.renameExclusivePreservingLock(temporary, to: destination)
            parked[index] = nil
            record(.moved(from: temporary, to: destination))
            resultURLs.append(destination)
            context.addCompleted(items: 1)
        }
    }

    func performGroup(_ sources: [URL], in parent: URL, name: String) throws {
        guard !sources.isEmpty else { return }
        for url in sources {
            try context.checkpoint()
            try requireExists(url)
            guard ItemListDiff.key(for: url.deletingLastPathComponent()) == ItemListDiff.key(for: parent) else {
                throw FileOperationError(.destinationInsideSource, url: url)
            }
        }
        try performNewFolder(in: parent, name: name, emptyOnly: true)
        guard let folder = resultURLs.first else { return }
        try forEachSource(sources, into: folder, mode: .move) { source in
            try requireExists(source)
            try moveItem(source, to: folder.appendingPathComponent(source.lastPathComponent), replacing: nil)
        }
    }

    func performNewFile(in folder: URL, name: String, template: URL?) throws {
        try context.retry?.check(folder)
        guard !name.isEmpty else { throw FileOperationError(.invalidName(.empty), url: folder) }
        if case .invalid(let problem) = RenameValidator.validate(
            name, currentName: "", hasExtension: false, isTaken: FinderNaming.takenChecker(in: folder)
        ) { throw FileOperationError(.invalidName(problem), url: folder) }
        let destination = folder.appendingPathComponent(name, isDirectory: false)
        if let template {
            try requireExists(template)
            guard let info = FileSystemPrimitives.lstatInfo(template), info.st_mode & S_IFMT == S_IFREG else {
                throw FileOperationError(.itemChanged, url: template)
            }
            try copyItem(template, to: destination, replacing: nil)
        } else {
            try AttributeFile.requireNoneOverwritten(byPlacing: destination)
            try Data().write(to: destination, options: .withoutOverwriting)
            context.addCompleted(items: 1)
        }
        record(.created(destination))
        resultURLs.append(destination)
    }
}

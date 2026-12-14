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
            if case .invalid(let problem) = RenameValidator.validate(change.name, for: change.url) {
                throw FileOperationError(.invalidName(problem), url: change.url)
            }
            let target = change.url.deletingLastPathComponent().appendingPathComponent(change.name)
            guard targets.insert(ItemListDiff.key(for: target).lowercased()).inserted else {
                throw FileOperationError(.alreadyExists, url: target)
            }
        }
        try forEachItem(changes, url: \.url) { try performRename($0.url, to: $0.name) }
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
        try forEachURL(sources) { source in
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
            try Data().write(to: destination, options: .withoutOverwriting)
            context.addCompleted(items: 1)
        }
        record(.created(destination))
        resultURLs.append(destination)
    }
}

import Foundation

/// 큐의 작업 스레드에서 첫 쓰기 전에 진행률과 대상 볼륨별 예상 공간을 함께 계산한다.
enum FilePreflight {
    struct Totals: Equatable {
        var items = 0
        var bytes: Int64 = 0
    }

    /// 항목 자신과 그 안의 모든 항목. 심볼릭 링크는 따라가지 않는다. 바이트는 일반 파일의 논리 크기 합.
    static func measure(_ url: URL, checkpoint: () throws -> Void) throws -> Totals {
        var totals = Totals(items: 1, bytes: FileSystemPrimitives.fileSize(url))
        guard FileSystemPrimitives.isDirectory(url) else { return totals }
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager().enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else { return totals }

        let requested = Set(keys)
        while true {
            try checkpoint()
            let finished = autoreleasepool {
                for _ in 0..<128 {
                    guard let child = enumerator.nextObject() as? URL else { return true }
                    totals.items += 1
                    if let values = try? child.resourceValues(forKeys: requested), values.isRegularFile == true {
                        totals.bytes = adding(totals.bytes, Int64(values.fileSize ?? 0))
                    }
                }
                return false
            }
            if finished { return totals }
        }
    }

    static func prepare(_ operation: FileOperation, context: FileOperationContext) throws {
        var totals = Totals()
        var volumes: [dev_t: (folder: URL, bytes: Int64)] = [:]

        func include(_ url: URL, in folder: URL, moving: Bool = false, staging: Bool = false) throws {
            try context.checkpoint()
            if moving && !context.tuning.forcesCrossVolumeMoves && FileSystemPrimitives.sameVolume(url, folder) {
                totals.items += 1
                return
            }
            if let children = context.retry?.children[url.path] {
                totals.items += 1
                for child in children { try include(child, in: folder, moving: moving) }
                return
            }
            let part = try measure(url, checkpoint: context.checkpoint)
            totals.items += part.items
            totals.bytes = adding(totals.bytes, part.bytes)
            guard part.bytes > 0, let device = FileSystemPrimitives.device(folder) else { return }
            // 여러 원본을 압축할 때는 묶어 둘 공간도 필요하다. 복제 가능한 파일은 실제로 덜 쓸 수 있다.
            let estimate = staging ? adding(part.bytes, part.bytes) : part.bytes
            let previous = volumes[device]
            volumes[device] = (previous?.folder ?? folder, adding(previous?.bytes ?? 0, estimate))
        }

        switch operation {
        case .copy(let urls, let folder), .move(let urls, let folder):
            let target = folder.resolvingSymlinksInPath()
            for url in urls { try include(url, in: target, moving: operation.kind == .move) }
        case .duplicate(let urls):
            for url in urls { try include(url, in: url.deletingLastPathComponent()) }
        case .compress(let urls):
            if let folder = urls.first?.deletingLastPathComponent() {
                for url in urls { try include(url, in: folder, staging: urls.count > 1) }
            }
            totals = Totals(items: urls.count)
        case .revert(let record):
            for case .moved(let from, let to) in record.effects {
                try include(to, in: from.deletingLastPathComponent(), moving: true)
            }
            totals = Totals(items: record.effects.count)
        case .newFile(let folder, _, let template?):
            try include(template, in: folder)
        case .group(let urls, _, _):
            totals.items = urls.count + 1
        case .newFolder, .rename:
            totals.items = 1
        default:
            totals.items = operation.sourceURLs.count
        }
        try context.checkpoint()
        context.setTotals(items: totals.items, bytes: totals.bytes)
        let capacity = context.tuning.availableCapacity ?? availableBytes
        for (folder, needed) in volumes.values {
            guard let available = capacity(folder), available >= 0, needed > available else { continue }
            guard context.confirmation != nil else { throw FileOperationError(.diskFull, url: folder) }
            try context.confirm(.insufficientSpace(folder: folder, required: needed, available: available))
        }
        try context.checkpoint()
    }

    private static func adding(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let sum = lhs.addingReportingOverflow(rhs)
        return sum.overflow ? .max : sum.partialValue
    }

    private static func availableBytes(_ folder: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? folder.resourceValues(forKeys: keys) else { return nil }
        return values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map { Int64($0) }
    }
}

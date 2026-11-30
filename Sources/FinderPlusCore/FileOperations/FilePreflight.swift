import Foundation

/// 작업 전체 크기를 센다. 작업 시작을 막지 않도록 다른 스레드에서 돌리고, 끝나면 진행률에 전체를 채운다.
enum FilePreflight {
    struct Totals: Equatable {
        var items = 0
        var bytes: Int64 = 0
    }

    /// 항목 자신과 그 안의 모든 항목. 심볼릭 링크는 따라가지 않는다. 바이트는 일반 파일의 논리 크기 합.
    static func measure(_ url: URL, isCancelled: () -> Bool = { false }) -> Totals {
        var totals = Totals(items: 1, bytes: FileSystemPrimitives.fileSize(url))
        guard FileSystemPrimitives.isDirectory(url) else { return totals }
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = FileManager().enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else { return totals }

        for case let child as URL in enumerator {
            totals.items += 1
            if let values = try? child.resourceValues(forKeys: Set(keys)), values.isRegularFile == true {
                totals.bytes += Int64(values.fileSize ?? 0)
            }
            if totals.items % 512 == 0, isCancelled() { break }
        }
        return totals
    }

    /// 작업 종류에 맞는 전체. 즉시 끝나는 작업(이름 바꾸기, 같은 볼륨 이동, 휴지통 등)은 최상위 항목만 센다.
    static func totals(for operation: FileOperation, tuning: FileOperationContext.Tuning, isCancelled: () -> Bool) -> Totals {
        switch operation {
        case .copy(let urls, _), .duplicate(let urls):
            return sum(urls) { measure($0, isCancelled: isCancelled) }
        case .move(let urls, let folder):
            return sum(urls) { url in
                let instant = !tuning.forcesCrossVolumeMoves && FileSystemPrimitives.sameVolume(url, folder)
                return instant ? Totals(items: 1) : measure(url, isCancelled: isCancelled)
            }
        default:
            return Totals(items: immediateItemCount(operation))
        }
    }

    /// 미리 셀 필요가 없는 작업의 항목 수. nil이면 따로 세야 한다.
    static func immediateTotals(for operation: FileOperation) -> Totals? {
        switch operation {
        case .copy, .duplicate, .move: return nil
        default: return Totals(items: immediateItemCount(operation))
        }
    }

    private static func immediateItemCount(_ operation: FileOperation) -> Int {
        switch operation {
        case .revert(let record): return record.effects.count
        case .newFolder, .rename: return 1
        default: return operation.sourceURLs.count
        }
    }

    private static func sum(_ urls: [URL], _ measure: (URL) -> Totals) -> Totals {
        urls.reduce(into: Totals()) { result, url in
            let part = measure(url)
            result.items += part.items
            result.bytes += part.bytes
        }
    }
}

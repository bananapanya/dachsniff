import AppKit
import QuickLookThumbnailing
import DachsniffCore

/// 썸네일 요청 하나. 셀이 재사용되거나 화면 밖으로 나가면 `cancel()`한다.
/// 같은 썸네일을 기다리는 요청이 모두 취소되면 생성도 취소된다.
final class ThumbnailRequest {
    fileprivate let id = UUID()
    fileprivate var onCancel: ((UUID) -> Void)?

    func cancel() {
        let onCancel = self.onCancel
        self.onCancel = nil
        onCancel?(id)
    }

    deinit { cancel() }
}

/// 완료는 비동기로 메인 큐에서 알린다. 스냅샷에서는 느린 생성과 취소를 재현한다.
protocol ThumbnailRendering {
    func render(_ request: QLThumbnailGenerator.Request, completion: @escaping (NSImage?) -> Void)
    func cancel(_ request: QLThumbnailGenerator.Request)
}

extension QLThumbnailGenerator: ThumbnailRendering {
    func render(_ request: QLThumbnailGenerator.Request, completion: @escaping (NSImage?) -> Void) {
        generateBestRepresentation(for: request) { representation, _ in
            let image = representation?.nsImage
            DispatchQueue.main.async { completion(image) }
        }
    }
}

/// 작은 칸은 Finder처럼 테두리와 그림자가 있는 아이콘으로, 큰 미리보기는 파일 내용을 자르지 않고 그대로 만든다.
enum ThumbnailStyle: Hashable {
    case icon
    case preview
}

/// 메인 큐에서만 쓴다. 같은 파일 버전의 가장 큰 썸네일 하나를 남겨 축소할 때도 쓴다.
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    static var defaultBudget: Int {
        min(192 << 20, max(64 << 20, Int(ProcessInfo.processInfo.physicalMemory / 128)))
    }

    private struct Version: Hashable {
        let path: String
        let modifiedAt: Date?
        let createdAt: Date?
        let size: Int64?
        let style: ThumbnailStyle

        init(_ item: FileItem, style: ThumbnailStyle) {
            self.style = style
            path = item.url.path
            modifiedAt = item.modifiedAt
            createdAt = item.createdAt
            size = item.size
        }
    }

    private struct Key: Hashable {
        let file: Version
        let pixels: Int
    }

    private struct Stored {
        let image: NSImage
        let pixels: Int
    }

    private final class Pending {
        let request: QLThumbnailGenerator.Request
        var waiters: [UUID: (NSImage) -> Void] = [:]
        var started = false

        init(url: URL, pixels: Int, scale: CGFloat, style: ThumbnailStyle) {
            let pixelScale = max(scale, 1)
            let side = CGFloat(pixels) / pixelScale
            request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: side, height: side), scale: pixelScale, representationTypes: .thumbnail)
            request.iconMode = style == .icon
        }
    }

    private let generator: ThumbnailRendering
    private let images: LRUCache<Version, Stored>
    private let failures = LRUCache<Key, TimeInterval>(countLimit: 2_048)
    private let budget: Int
    private let concurrency: Int
    private let uptime: () -> TimeInterval
    private var pending: [Key: Pending] = [:]
    private var waiting = [Key]()
    private var running = 0
    private var scheduled = false
    private var pressure: Observation?
    var cachedBytes: Int { images.totalCost }
    var pendingCount: Int { pending.count }

    init(costLimit: Int = ThumbnailCache.defaultBudget, maxConcurrent: Int = 4,
         generator: ThumbnailRendering = QLThumbnailGenerator.shared,
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.generator = generator
        self.uptime = uptime
        budget = costLimit
        concurrency = max(1, maxConcurrent)
        images = LRUCache(countLimit: 2_048, costLimit: costLimit)
        pressure = CachePressure.shared.observers.add { [weak self] critical in
            guard let self else { return }
            if critical { self.removeAll() }
            else { self.images.trim(toCount: 512, cost: self.budget / 4) }
        }
    }

    func icon(for item: FileItem) -> NSImage { MetadataLookup.icons.icon(for: item) }

    /// 큰 단계의 이미지는 그대로 축소한다. 작은 이미지는 새 썸네일이 도착할 때까지 쓴다.
    func image(for item: FileItem, pointSize: CGFloat, scale: CGFloat,
               style: ThumbnailStyle = .icon) -> (image: NSImage, isFinal: Bool) {
        guard !item.isBrowsable else { return (icon(for: item), true) }
        let key = key(for: item, pointSize: pointSize, scale: scale, style: style)
        let stored = images.value(for: key.file)
        let final = (stored?.pixels ?? 0) >= key.pixels || temporarilyUnavailable(key)
        // 미리보기가 아직 없으면 목록에서 이미 만든 아이콘 썸네일을 잠시 보여 준다.
        let placeholder = style == .preview ? images.peek(Version(item, style: .icon))?.image : nil
        return (stored?.image ?? placeholder ?? icon(for: item), final)
    }

    /// 화면 밖으로 나가면 토큰을 놓아 대기 중인 생성까지 취소한다. 큰 미리보기를 먼저 만든다.
    func requestThumbnail(
        for item: FileItem, pointSize: CGFloat, scale: CGFloat, style: ThumbnailStyle = .icon, priority: Bool = false,
        completion: @escaping (NSImage) -> Void
    ) -> ThumbnailRequest? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !item.isBrowsable else { return nil }
        let wanted = key(for: item, pointSize: pointSize, scale: scale, style: style)
        guard (images.peek(wanted.file)?.pixels ?? 0) < wanted.pixels, !temporarilyUnavailable(wanted) else { return nil }

        // 큰 이미지가 이미 생성 중이라면 같은 파일의 작은 요청도 그 결과를 기다린다.
        let key = ThumbnailSizing.pixelBuckets.lazy.filter { $0 >= wanted.pixels }
            .map { Key(file: wanted.file, pixels: $0) }.first { self.pending[$0] != nil } ?? wanted
        let token = ThumbnailRequest()
        token.onCancel = { [weak self] id in self?.removeWaiter(id, for: key) }
        if let entry = pending[key] {
            entry.waiters[token.id] = completion
            if priority && !entry.started {
                waiting.removeAll { $0 == key }
                waiting.insert(key, at: 0)
            }
            return token
        }
        let entry = Pending(url: item.url, pixels: key.pixels, scale: scale, style: style)
        entry.waiters[token.id] = completion
        pending[key] = entry
        if priority { waiting.insert(key, at: 0) } else { waiting.append(key) }
        schedule()
        return token
    }

    /// 같은 런 루프 안에 재사용된 칸은 Quick Look에 요청조차 보내지 않는다.
    private func schedule() {
        guard !scheduled, running < concurrency, !waiting.isEmpty else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in self?.drain() }
    }

    private func drain() {
        scheduled = false
        while running < concurrency, !waiting.isEmpty {
            let key = waiting.removeFirst()
            guard let entry = pending[key] else { continue }
            if let stored = images.value(for: key.file), stored.pixels >= key.pixels {
                pending[key] = nil
                for callback in entry.waiters.values { callback(stored.image) }
                continue
            }
            running += 1
            entry.started = true
            generator.render(entry.request) { [weak self, weak entry] image in
                guard let self, let entry, self.pending[key] === entry else { return }
                self.pending[key] = nil
                self.running -= 1
                if let image {
                    if (self.images.peek(key.file)?.pixels ?? 0) < key.pixels {
                        self.images.insert(Stored(image: image, pixels: key.pixels), for: key.file,
                                           cost: self.cost(of: image, pixels: key.pixels))
                    }
                    for callback in entry.waiters.values { callback(image) }
                } else {
                    // 네트워크나 iCloud의 일시적인 실패가 영구적으로 남지 않게 한다.
                    self.failures.insert(self.uptime() + 30, for: key)
                }
                self.schedule()
            }
        }
    }

    func removeAll() {
        images.removeAll()
        failures.removeAll()
    }

    private func temporarilyUnavailable(_ key: Key) -> Bool {
        guard let until = failures.peek(key) else { return false }
        if until > uptime() { return true }
        failures.remove(key)
        return false
    }

    private func key(for item: FileItem, pointSize: CGFloat, scale: CGFloat, style: ThumbnailStyle) -> Key {
        Key(file: Version(item, style: style), pixels: ThumbnailSizing.bucket(forPoints: Double(pointSize), scale: Double(scale)))
    }

    private func removeWaiter(_ id: UUID, for key: Key) {
        guard let entry = pending[key] else { return }
        entry.waiters[id] = nil
        guard entry.waiters.isEmpty else { return }
        guard entry.started else {
            pending[key] = nil
            waiting.removeAll { $0 == key }
            return
        }
        // 다시 배치하면 칸들이 요청을 놓고 같은 차례에 다시 건다. 바로 취소하면 자주 바뀌는 폴더에서는 썸네일이 끝나지 않는다.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pending[key] === entry, entry.waiters.isEmpty else { return }
            self.pending[key] = nil
            self.running -= 1
            self.generator.cancel(entry.request)
            self.schedule()
        }
    }

    private func cost(of image: NSImage, pixels: Int) -> Int {
        let bytes = image.representations.reduce(0) { sum, rep in
            let row = (rep as? NSBitmapImageRep)?.bytesPerRow ?? rep.pixelsWide * 4
            return sum + max(row, rep.pixelsWide * 4) * rep.pixelsHigh
        }
        return bytes > 0 ? bytes : pixels * pixels * 4
    }
}

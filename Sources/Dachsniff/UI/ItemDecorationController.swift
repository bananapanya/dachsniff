import AppKit
import DachsniffCore

/// 칸 하나의 항목 장식(태그 점, iCloud 상태). 네 보기 방식이 같이 쓴다(`FileItemInteractions.decorations`).
///
/// - 화면은 칸을 채울 때 `decoration(for:)`로 묻는다. 아직 모르면 nil을 돌려주고 읽기를 예약한다. 화면이 채우는 칸은
///   보이는 칸뿐이므로 보이는 항목만 읽는다. 예약은 런 루프 한 바퀴 동안 모았다가 백그라운드에서 `batchSize`개씩 읽는다.
/// - 읽은 값이 바뀐 항목만 `onUpdate`로 알린다(메인 스레드). 화면은 그 항목의 칸만 다시 그린다.
/// - 태그·속성 변경 알림(`TagCenter`, `InfoWindowPresenter`)과 실시간 갱신(`invalidate`)이 오면 다시 읽는다.
///   다시 읽는 동안에는 옛 값을 그대로 보여 준다(깜빡이지 않게).
final class ItemDecorationController {
    /// 스냅샷 시나리오가 iCloud 없이 배지를 확인하려고 넣는 가짜 상태. nil을 돌려주면 실제 상태를 쓴다.
    static var cloudOverride: ((URL) -> CloudSyncInfo?)?

    /// 장식이 바뀐 항목의 키(`ItemListDiff.key`).
    var onUpdate: ((Set<String>) -> Void)?

    private final class Entry {
        let url: URL
        var decoration: ItemDecoration?
        init(_ url: URL) { self.url = url }
    }

    private let limit = 1_024
    private lazy var cache = LRUCache<String, Entry>(countLimit: limit)
    var retainedCount: Int { cache.count }
    var waitingCount: Int { queue.waitingCount }
    private var queue = DecorationRequestQueue<String>(batchSize: 64)
    private var flushScheduled = false
    private var loading: BlockOperation?
    private var cloudMenu: (keys: Set<String>, ready: ([CloudSyncInfo]) -> Void)?
    private var observations: [Any] = []
    // 응답 없는 볼륨 하나 때문에 다른 탭과 새 폴더의 장식까지 기다리지 않게 한다.
    private static let workQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "local.dachsniff.decorations"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 3
        return queue
    }()

    init() {
        observations = [TagCenter.didChangeNotification, InfoWindowPresenter.attributesDidChangeNotification].map { name in
            NotificationObservation(name: name, object: nil, receiving: { [weak self] note in
                let changed = note.userInfo?[TagCenter.changedURLsKey] as? [URL] ?? []
                self?.invalidate(changed)
            })
        }
        observations.append(CachePressure.shared.observers.add { [weak self] critical in
            self?.trim(toCount: critical ? 128 : 512)
        })
    }

    private func trim(toCount count: Int) {
        cache.trim(toCount: count)
        queue.retainWaiting { cache.peek($0) != nil }
    }

    deinit { loading?.cancel() }

    // MARK: - 조회

    /// 아는 장식. 모르면 nil을 돌려주고 읽기를 예약한다.
    func decoration(for url: URL) -> ItemDecoration? {
        let key = ItemListDiff.key(for: url)
        if let entry = cache.value(for: key) { return entry.decoration }
        cache.insert(Entry(url), for: key)
        queue.invalidate([key])
        if queue.waitingCount > limit + 256 { trim(toCount: limit) }
        scheduleFlush()
        return nil
    }

    /// 읽어 둔 장식만(예약하지 않는다). 메뉴처럼 바로 답해야 하는 곳에서 쓴다.
    func cachedDecoration(for url: URL) -> ItemDecoration? {
        cache.value(for: ItemListDiff.key(for: url))?.decoration
    }

    /// 갱신 대기 중인 항목이 하나라도 있으면 메뉴가 최신 태그를 따로 읽도록 한다.
    func cachedTagSelection(for targets: [URL]) -> TagSelection? {
        var tags: [[FinderTag]] = []
        for url in targets {
            let key = ItemListDiff.key(for: url)
            guard let decoration = cache.value(for: key)?.decoration, !queue.isPending(key) else { return nil }
            tags.append(decoration.tags)
        }
        return TagSelection(tags)
    }

    /// 메뉴는 캐시로 바로 열고, 모르는 항목은 화면과 같은 읽기를 공유한다.
    /// 전체 선택으로 폴더 전체를 읽지 않도록 메뉴만을 위한 추가 조회는 50개로 제한한다.
    func menuCloudStates(for targets: [URL], whenReady: @escaping ([CloudSyncInfo]) -> Void) -> [CloudSyncInfo] {
        cloudMenu = nil
        var download: CloudSyncInfo?
        var evict: CloudSyncInfo?
        var pending = Set<String>()
        var missing: [String: URL] = [:]
        for url in targets {
            let key = ItemListDiff.key(for: url)
            if queue.isPending(key), cache.value(for: key) != nil {
                pending.insert(key)
            } else if let cloud = cache.value(for: key)?.decoration?.cloud {
                if cloud.canDownload { download = cloud }
                if cloud.canEvict { evict = cloud }
                if let download, let evict { return [download, evict] }
            } else if missing.count < 50 {
                pending.insert(key)
                missing[key] = url
            }
        }
        if !pending.isEmpty {
            cloudMenu = (pending, whenReady)
        }
        if !missing.isEmpty {
            for (key, url) in missing { cache.insert(Entry(url), for: key) }
            queue.invalidate(Array(missing.keys))
            if queue.waitingCount > limit + 256 { trim(toCount: limit) }
            scheduleFlush()
        }
        return [download, evict].compactMap { $0 }
    }

    func cancelCloudMenu() { cloudMenu = nil }

    // MARK: - 무효화

    /// 이 항목들을 다시 읽는다(태그·속성이 바뀌었거나 실시간 갱신이 알린 이름).
    func invalidate(_ changed: [URL]) {
        // 알림은 모든 탭에 온다. 아직 보지 않은 항목은 화면에 나타날 때 처음 읽는다.
        guard !changed.isEmpty, cache.count > 0 else { return }
        let keys = changed.compactMap { url -> String? in
            let key = ItemListDiff.key(for: url)
            return cache.peek(key) == nil ? nil : key
        }
        guard !keys.isEmpty else { return }
        queue.invalidate(keys)
        scheduleFlush()
    }

    /// 읽어 둔 것 가운데 `folder` 바로 아래 항목을 모두 다시 읽는다(⌘R, 폴더 전체가 바뀐 실시간 갱신).
    /// `folder`가 nil이면 읽어 둔 것 전부.
    func invalidateAll(in folder: URL? = nil) {
        let prefix = folder.map { ItemListDiff.key(for: $0) }
        let keys = cache.keys.filter { key in
            guard let prefix, let url = cache.peek(key)?.url else { return prefix == nil }
            return ItemListDiff.key(for: url.deletingLastPathComponent()) == prefix
        }
        queue.invalidate(Array(keys))
        scheduleFlush()
    }

    /// 다른 폴더로 갔을 때. 기억과 기다리던 예약을 버린다(보이는 칸이 다시 묻는다).
    func reset() {
        loading?.cancel()
        loading = nil
        cloudMenu = nil
        cache.removeAll()
        // 이전 폴더에서 읽던 키도 잊어야 바로 뒤로 갔을 때 같은 항목을 다시 예약할 수 있다.
        queue = DecorationRequestQueue(batchSize: queue.batchSize)
    }

    // MARK: - 읽기

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.flushScheduled = false
            self?.loadNextBatch()
        }
    }

    private func loadNextBatch() {
        guard loading == nil else { return }
        if queue.waitingCount > limit { queue.retainWaiting { cache.peek($0) != nil } }
        let keys = queue.nextBatch()
        guard !keys.isEmpty else { return }
        let requested = keys.compactMap { key in cache.peek(key).map { (key, $0.url) } }
        let operation = BlockOperation()
        loading = operation
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let operation else { return }
            let loaded = ItemDecorationLoader().load(requested.map(\.1), isCancelled: { operation.isCancelled })
            DispatchQueue.main.async { [weak self] in
                guard let self, self.loading === operation else { return }
                self.receive(loaded, requested: requested, keys: keys)
            }
        }
        Self.workQueue.addOperation(operation)
    }

    private func receive(_ loaded: [URL: ItemDecoration], requested: [(String, URL)], keys: [String]) {
        loading = nil
        queue.finish(keys)
        var changed = Set<String>()
        var menuStates = [CloudSyncInfo]()
        for (key, url) in requested where !queue.isPending(key) {
            guard let entry = cache.peek(key), var decoration = loaded[url] else { continue }
            if let cloud = Self.cloudOverride?(url) {
                decoration = ItemDecoration(tags: decoration.tags, cloud: cloud)
            }
            // 처음 읽은 항목이 장식 없음이면 칸은 이미 빈 채로 그려져 있다.
            if (entry.decoration ?? .empty) != decoration { changed.insert(key) }
            entry.decoration = decoration
            if cloudMenu?.keys.remove(key) != nil { menuStates.append(decoration.cloud) }
        }
        if !menuStates.isEmpty { cloudMenu?.ready(menuStates) }
        if cloudMenu?.keys.isEmpty == true { cloudMenu = nil }
        if !changed.isEmpty { onUpdate?(changed) }
        if !queue.isIdle { loadNextBatch() }
    }
}

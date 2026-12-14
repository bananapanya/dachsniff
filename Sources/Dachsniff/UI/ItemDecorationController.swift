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

    private var cache: [String: ItemDecoration] = [:]
    private var urls: [String: URL] = [:]
    private var queue = DecorationRequestQueue<String>(batchSize: 64)
    private var flushScheduled = false
    private var isLoading = false
    private var generation = 0
    private var observations: [Any] = []
    private let loader = ItemDecorationLoader()
    private static let workQueue = DispatchQueue(label: "local.dachsniff.decorations", qos: .utility)

    init() {
        observations = [TagCenter.didChangeNotification, InfoWindowPresenter.attributesDidChangeNotification].map { name in
            NotificationObservation(name: name, object: nil, receiving: { [weak self] note in
                let changed = note.userInfo?[TagCenter.changedURLsKey] as? [URL] ?? []
                self?.invalidate(changed)
            })
        }
    }

    // MARK: - 조회

    /// 아는 장식. 모르면 nil을 돌려주고 읽기를 예약한다.
    func decoration(for url: URL) -> ItemDecoration? {
        let key = ItemListDiff.key(for: url)
        if let known = cache[key] { return known }
        urls[key] = url
        queue.request([key])
        scheduleFlush()
        return nil
    }

    /// 읽어 둔 장식만(예약하지 않는다). 메뉴처럼 바로 답해야 하는 곳에서 쓴다.
    func cachedDecoration(for url: URL) -> ItemDecoration? {
        cache[ItemListDiff.key(for: url)]
    }

    /// 갱신 대기 중인 항목이 하나라도 있으면 메뉴가 최신 태그를 따로 읽도록 한다.
    func cachedTagSelection(for targets: [URL]) -> TagSelection? {
        var tags: [[FinderTag]] = []
        for url in targets {
            let key = ItemListDiff.key(for: url)
            guard let decoration = cache[key], !queue.isPending(key) else { return nil }
            tags.append(decoration.tags)
        }
        return TagSelection(tags)
    }

    /// 메뉴가 바로 답해야 할 때의 iCloud 상태. 읽어 둔 것을 쓰고, 없으면 그 자리에서 읽어 기억한다
    /// (메뉴 대상은 보통 몇 개뿐이다. `syncLimit`개가 넘으면 읽지 않은 항목은 iCloud 아님으로 본다).
    func cloudStates(for targets: [URL], syncLimit: Int = 50) -> [CloudSyncInfo] {
        var budget = syncLimit
        return targets.map { url in
            let key = ItemListDiff.key(for: url)
            if let known = cache[key] { return known.cloud }
            guard budget > 0 else { return .notInCloud }
            budget -= 1
            var decoration = loader.load([url])[url] ?? .empty
            if let cloud = Self.cloudOverride?(url) { decoration = ItemDecoration(tags: decoration.tags, cloud: cloud) }
            cache[key] = decoration
            urls[key] = url
            return decoration.cloud
        }
    }

    // MARK: - 무효화

    /// 이 항목들을 다시 읽는다(태그·속성이 바뀌었거나 실시간 갱신이 알린 이름).
    func invalidate(_ changed: [URL]) {
        guard !changed.isEmpty else { return }
        let keys = changed.map { url -> String in
            let key = ItemListDiff.key(for: url)
            urls[key] = url
            return key
        }
        queue.invalidate(keys)
        scheduleFlush()
    }

    /// 읽어 둔 것 가운데 `folder` 바로 아래 항목을 모두 다시 읽는다(⌘R, 폴더 전체가 바뀐 실시간 갱신).
    /// `folder`가 nil이면 읽어 둔 것 전부.
    func invalidateAll(in folder: URL? = nil) {
        let prefix = folder.map { ItemListDiff.key(for: $0) }
        let keys = cache.keys.filter { key in
            guard let prefix, let url = urls[key] else { return prefix == nil }
            return ItemListDiff.key(for: url.deletingLastPathComponent()) == prefix
        }
        queue.invalidate(Array(keys))
        scheduleFlush()
    }

    /// 다른 폴더로 갔을 때. 기억과 기다리던 예약을 버린다(보이는 칸이 다시 묻는다).
    func reset() {
        generation += 1
        cache.removeAll()
        urls.removeAll()
        queue.cancelWaiting()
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
        guard !isLoading else { return }
        let keys = queue.nextBatch()
        guard !keys.isEmpty else { return }
        isLoading = true
        let requested = keys.compactMap { key in urls[key].map { (key, $0) } }
        let loader = self.loader
        let current = generation
        Self.workQueue.async { [weak self] in
            let loaded = loader.load(requested.map(\.1))
            DispatchQueue.main.async {
                self?.receive(loaded, requested: requested, keys: keys, generation: current)
            }
        }
    }

    private func receive(_ loaded: [URL: ItemDecoration], requested: [(String, URL)], keys: [String], generation: Int) {
        isLoading = false
        queue.finish(keys)
        if generation == self.generation {
            var changed = Set<String>()
            for (key, url) in requested {
                guard var decoration = loaded[url] else { continue }
                if let cloud = Self.cloudOverride?(url) {
                    decoration = ItemDecoration(tags: decoration.tags, cloud: cloud)
                }
                // 처음 읽은 항목이 장식 없음이면 칸은 이미 빈 채로 그려져 있다.
                if (cache[key] ?? .empty) != decoration { changed.insert(key) }
                cache[key] = decoration
            }
            if !changed.isEmpty { onUpdate?(changed) }
        }
        if !queue.isIdle { loadNextBatch() }
    }
}

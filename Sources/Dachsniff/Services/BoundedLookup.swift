import AppKit
import DachsniffCore
import UniformTypeIdentifiers

/// 경로마다 메타데이터(아이콘, 표시 이름)를 백그라운드에서 읽고, 메인 스레드는 잠깐만 기다리는 조회.
///
/// `icon(forFile:)`·`displayName(atPath:)`은 경로의 속성을 읽는데(`getattrlist`, LaunchServices), 동의를 기다리거나
/// 응답하지 않는 항목에서는 1분 가까이 멈춘다(이 기계에서 `/Applications`의 앱 하나가 그랬다). 그래서 메인 스레드는
/// 결과를 잠깐(`waitLimit`)만 기다리고, 늦으면 부른 쪽이 준 자리 표시를 쓴 뒤 읽히면 `observe`로 알린다.
/// 한 번 늦은 읽기가 끝나기 전에는 다른 경로도 기다리지 않는다(같이 멈췄을 가능성이 크고, 항목마다 기다리면 화면이 끊긴다).
///
/// 읽기는 직렬 큐 하나에서 한다: 멈춘 항목이 있어도 스레드가 늘지 않는다(그동안 다른 항목은 자리 표시로 보인다).
/// 메인 스레드에서만 쓴다.
final class BoundedLookup<Value> {
    private struct Entry: Equatable {
        let value: Value
        /// 값이 같은지 알 수 없어(그림) 읽힐 때마다 새 값으로 본다.
        static func == (lhs: Entry, rhs: Entry) -> Bool { false }
    }

    /// 평소 기다리는 한도. 보통 읽기는 1ms 안쪽이라 기다리는 동안 끝난다.
    private static var waitLimit: TimeInterval { 0.1 }
    /// 스냅샷 모드에서 기다리는 한도. 찍힌 그림과 로그가 일정하도록 길게 두되, 멈춘 항목 하나로 찍기가 늦어지지 않게 한다.
    private static var snapshotWaitLimit: TimeInterval { 1 }

    private let cache: BackgroundValueCache<String, Entry>
    private let observers = ObserverList<Set<String>>()
    /// 기다리다 놓친(아직 읽는 중인) 경로. 비어 있지 않으면 새 경로도 기다리지 않는다.
    private var stalled: Set<String> = []
    /// 자리 표시나 옛 값을 돌려준 경로. 읽히면 알린다.
    private var placeheld: Set<String> = []
    // 직렬 읽기가 멎거나 빠르게 스크롤해도 지나간 경로마다 작업을 쌓지 않는다.
    private let deferred = LRUCache<String, Bool>(countLimit: 1_024)
    private var pressure: Observation?
    /// 늦게 도착해 알릴 경로(`ItemListDiff.key`). 한 번에 모아 알린다.
    private var arrived: Set<String> = []

    init(label: String, countLimit: Int, resolve: @escaping (String) -> Value) {
        cache = BackgroundValueCache(
            workQueue: DispatchQueue(label: label, qos: .userInitiated),
            countLimit: countLimit,
            resolve: { Entry(value: resolve($0)) })
        cache.onChange = { [weak self] path in self?.didResolve(path) }
        pressure = CachePressure.shared.observers.add { [weak self] critical in
            self?.cache.trim(toCount: critical ? 128 : countLimit / 2)
            self?.deferred.trim(toCount: critical ? 128 : 512)
        }
    }

    /// 자리 표시로 그렸다가 늦게 읽힌 경로들(`ItemListDiff.key`). 메인 스레드에서 불린다. 반환값을 들고 있는 동안만 불린다.
    func observe(_ handler: @escaping (Set<String>) -> Void) -> Observation {
        observers.add(handler)
    }

    /// 행마다 대기 시간이 누적되지 않도록 갱신 알림을 받는 목록에서는 기다리지 않는다.
    func value(forPath path: String, waitForResult: Bool = true, placeholder: () -> Value) -> Value {
        if let entry = cache.value(for: path) { return entry.value }
        if !waitForResult, placeheld.count >= 32, !placeheld.contains(path) {
            deferred.insert(true, for: path)
            return placeholder()
        }
        deferred.remove(path)
        cache.request(path)
        if waitForResult, stalled.isEmpty {
            let limit = DebugSnapshot.isActive ? Self.snapshotWaitLimit : Self.waitLimit
            if !cache.wait(for: [path], timeout: limit) {
                stalled.insert(path)
            } else if let entry = cache.value(for: path) {
                return entry.value
            }
        }
        placeheld.insert(path)
        return placeholder()
    }

    /// 파일이 바뀌었을 수 있을 때. 이미 읽어 둔 것만 다시 읽는다. 새 값이 올 때까지 옛 값을 쓰고, 오면 알린다.
    func refresh(_ paths: some Sequence<String>) {
        for path in paths where cache.value(for: path) != nil && cache.refresh(path) { placeheld.insert(path) }
    }

    private func didResolve(_ path: String) {
        stalled.remove(path)
        guard placeheld.remove(path) != nil else { return }
        while placeheld.count < 32, let next = deferred.mostRecentKey {
            deferred.remove(next)
            if cache.request(next) || cache.isPending(next) { placeheld.insert(next) }
        }
        let isFirst = arrived.isEmpty
        arrived.insert(ItemListDiff.key(for: URL(fileURLWithPath: path, isDirectory: false)))
        guard isFirst else { return }
        // 빠르게 이어지는 아이콘 갱신을 한 프레임에 모아 보이는 행을 한 번만 훑는다.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(16)) { [weak self] in
            guard let self else { return }
            let keys = self.arrived
            self.arrived = []
            self.observers.notify(keys)
        }
    }
}

/// 앱 공용 조회.
enum MetadataLookup {
    /// 파일 아이콘(목록 보기 행, “다음으로 열기” 메뉴).
    static let icons = BoundedLookup<NSImage>(label: "Dachsniff.MetadataLookup.icons", countLimit: 4_000) {
        NSWorkspace.shared.icon(forFile: $0)
    }

    /// 표시 이름(“다음으로 열기” 메뉴의 앱 이름).
    static let names = BoundedLookup<String>(label: "Dachsniff.MetadataLookup.names", countLimit: 1_000) {
        FileManager.default.displayName(atPath: $0)
    }
}

// MARK: - 아이콘

extension BoundedLookup where Value == NSImage {
    /// 파일 아이콘. 늦으면 디스크를 읽지 않는 종류 아이콘(확장자·폴더·앱).
    func icon(for item: FileItem) -> NSImage {
        value(forPath: item.url.path, waitForResult: false) {
            Self.typeIcon(for: item.url, isDirectory: item.isDirectory, isBrowsable: item.isBrowsable)
        }
    }

    static func typeIcon(for url: URL, isDirectory: Bool, isBrowsable: Bool) -> NSImage {
        let type: UTType
        if isBrowsable {
            type = .folder
        } else if url.pathExtension == "app" {
            type = .applicationBundle
        } else {
            type = UTType(filenameExtension: url.pathExtension) ?? (isDirectory ? .folder : .data)
        }
        return NSWorkspace.shared.icon(for: type)
    }
}

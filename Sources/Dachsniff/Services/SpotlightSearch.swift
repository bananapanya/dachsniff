import Foundation
import DachsniffCore

/// Spotlight(`NSMetadataQuery`)로 이름·내용을 검색한다. 결과는 찾는 대로 묶음으로 `FileItem` 값으로 넘긴다.
///
/// Spotlight는 숨김·시스템 경로를 색인하지 않으므로 이름만 찾을 때는 퀵서치가 낫다. 이것은 "내용 포함"과
/// 폴더 안 검색(⌘F)에 쓴다. 메인 스레드에서만 쓴다(질의를 메인 런 루프에서 돌린다).
final class SpotlightSearch {
    enum Scope: Equatable {
        /// 이 폴더와 그 아래 전부.
        case folder(URL)
        /// 이 Mac의 로컬 볼륨 전부.
        case thisMac
    }

    /// 새로 찾은 항목 묶음. 앞서 넘긴 항목은 다시 넘기지 않는다.
    var onResults: (([FileItem]) -> Void)?
    /// 처음 모으기가 끝났거나 상한에 닿아 멈췄을 때 한 번. `capped`면 결과가 더 있을 수 있다.
    var onFinish: ((_ total: Int, _ capped: Bool) -> Void)?

    /// 넘길 결과의 상한. 넘으면 질의를 멈춘다.
    let maxResults: Int
    private(set) var isRunning = false
    private var query: NSMetadataQuery?
    private var deliveredPaths = Set<String>()
    /// 처음 모으는 동안에는 결과가 뒤에 붙기만 하므로 여기부터 읽는다.
    private var scannedCount = 0
    /// 찾았지만 아직 읽지 않은 항목.
    private var unread: ArraySlice<NSMetadataItem> = []
    /// 읽었지만 아직 넘기지 않은 항목.
    private var batch: [FileItem] = []
    private var lastDelivery: TimeInterval = 0
    private var isReading = false
    /// 처음 모으기가 끝났지만 남은 항목을 읽느라 아직 알리지 않았다.
    private var owesFinish = false
    private var notificationTokens: [NSObjectProtocol] = []

    /// 한 번에 메인 스레드를 잡는 시간. 수천 개를 이어서 읽으면 화면이 1초쯤 멈춘다.
    private static let readLimit: TimeInterval = 0.012
    /// 결과를 넘기는 간격. 넘길 때마다 목록을 다시 정렬하므로 조각마다 넘기지 않는다.
    private static let deliveryInterval: TimeInterval = 0.25

    init(maxResults: Int = 5000) {
        self.maxResults = maxResults
    }

    deinit {
        // 메인 스레드에서 해제된다는 전제(소유자가 뷰 컨트롤러).
        query?.stop()
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    /// 앞 검색을 취소하고 새로 시작한다. 조건이 될 낱말이 없으면 시작하지 않고 false.
    @discardableResult
    func start(text: String, includesContent: Bool, scope: Scope) -> Bool {
        guard let queryString = SpotlightQueryString.make(text: text, includesContent: includesContent) else {
            cancel()
            return false
        }
        return start(query: queryString, scope: scope)
    }

    /// 만들어 둔 질의 문자열로 시작한다(태그 검색처럼 이름이 아닌 조건). 질의가 잘못됐으면 false.
    @discardableResult
    func start(query queryString: String, scope: Scope) -> Bool {
        cancel()
        guard let predicate = NSPredicate(fromMetadataQueryString: queryString) else { return false }

        let query = NSMetadataQuery()
        query.predicate = predicate
        switch scope {
        case .folder(let url): query.searchScopes = [url]
        case .thisMac: query.searchScopes = [NSMetadataQueryLocalComputerScope]
        }
        query.notificationBatchingInterval = 0.25
        // 미리 받지 않으면 항목마다 속성을 하나씩 물어, 결과 5000개를 읽는 데 10초 가까이 걸린다.
        query.valueListAttributes = Self.attributes

        let center = NotificationCenter.default
        notificationTokens = [
            center.addObserver(forName: .NSMetadataQueryGatheringProgress, object: query, queue: .main) { [weak self] _ in
                self?.collectGathered(finished: false)
            },
            center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { [weak self] _ in
                self?.collectGathered(finished: true)
            },
            center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { [weak self] note in
                let added = note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] ?? []
                self?.read(added, finished: false)
            },
        ]
        self.query = query
        isRunning = query.start()
        if !isRunning { cancel() }
        return isRunning
    }

    /// 진행 중인 검색을 멈춘다. 이후 콜백은 오지 않는다.
    func cancel() {
        query?.stop()
        query = nil
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens = []
        deliveredPaths = []
        scannedCount = 0
        unread = []
        batch = []
        lastDelivery = 0
        isReading = false
        owesFinish = false
        isRunning = false
    }

    // MARK: - 결과 모으기

    private func collectGathered(finished: Bool) {
        guard let query else { return }
        query.disableUpdates()
        let count = query.resultCount
        var items: [NSMetadataItem] = []
        while scannedCount < count, deliveredPaths.count + unread.count + items.count < maxResults {
            if let item = query.result(at: scannedCount) as? NSMetadataItem { items.append(item) }
            scannedCount += 1
        }
        query.enableUpdates()
        read(items, finished: finished)
    }

    private func read(_ items: [NSMetadataItem], finished: Bool) {
        guard query != nil else { return }
        unread.append(contentsOf: items)
        if finished { owesFinish = true }
        if !isReading { readSome() }
    }

    /// 읽을 것이 남았으면 다른 이벤트를 처리한 뒤 이어서 읽는다.
    private func readSome() {
        guard let query else { return }
        let started = ProcessInfo.processInfo.systemUptime
        while deliveredPaths.count < maxResults, let item = unread.popFirst() {
            if let fileItem = Self.fileItem(from: item), deliveredPaths.insert(fileItem.url.path).inserted {
                batch.append(fileItem)
            }
            if ProcessInfo.processInfo.systemUptime - started > Self.readLimit { break }
        }
        let isCapped = deliveredPaths.count >= maxResults
        isReading = !isCapped && !unread.isEmpty

        if !batch.isEmpty, !isReading || started - lastDelivery >= Self.deliveryInterval {
            let ready = batch
            batch = []
            lastDelivery = started
            onResults?(ready)
            // 결과를 받은 쪽이 검색을 끝냈거나 새로 시작했을 수 있다.
            guard self.query === query else { return }
        }
        if isCapped {
            // 상한에 닿으면 더 모으지 않는다. 완료는 한 번만 알린다.
            let total = deliveredPaths.count
            cancel()
            onFinish?(total, true)
        } else if isReading {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.query === query else { return }
                self.readSome()
            }
        } else if owesFinish {
            // 처음 모으기가 끝난 뒤에도 실시간 갱신은 이어진다(새로 생긴 파일이 묶음으로 온다).
            owesFinish = false
            onFinish?(deliveredPaths.count, false)
        }
    }

    /// `fileItem(from:)`이 읽는 속성 모두.
    private static let attributes = [
        NSMetadataItemPathKey, NSMetadataItemContentTypeTreeKey, NSMetadataItemFSNameKey, NSMetadataItemFSSizeKey,
        NSMetadataItemFSContentChangeDateKey, NSMetadataItemFSCreationDateKey, NSMetadataItemKindKey,
    ]

    /// 표시에 필요한 속성만 읽는다. 경로가 없으면(이미 지워진 항목 등) 버린다.
    static func fileItem(from item: NSMetadataItem) -> FileItem? {
        guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
        let types = item.value(forAttribute: NSMetadataItemContentTypeTreeKey) as? [String] ?? []
        let isPackage = types.contains("com.apple.package")
        let isDirectory = isPackage || types.contains("public.folder") || types.contains("public.directory")
        let name = item.value(forAttribute: NSMetadataItemFSNameKey) as? String ?? (path as NSString).lastPathComponent
        let size = (item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber)?.int64Value
        return FileItem(
            url: URL(fileURLWithPath: path, isDirectory: isDirectory),
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: name.hasPrefix("."),
            size: isDirectory && !isPackage ? nil : size,
            modifiedAt: item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date,
            createdAt: item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date,
            kind: item.value(forAttribute: NSMetadataItemKindKey) as? String
        )
    }
}

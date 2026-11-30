import Foundation
import FinderPlusCore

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
    private var notificationTokens: [NSObjectProtocol] = []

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
        query.valueListAttributes = []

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
                self?.deliver(added, finished: false)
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
        isRunning = false
    }

    // MARK: - 결과 모으기

    private func collectGathered(finished: Bool) {
        guard let query else { return }
        query.disableUpdates()
        let count = query.resultCount
        var items: [NSMetadataItem] = []
        while scannedCount < count, deliveredPaths.count + items.count < maxResults {
            if let item = query.result(at: scannedCount) as? NSMetadataItem { items.append(item) }
            scannedCount += 1
        }
        query.enableUpdates()
        deliver(items, finished: finished)
    }

    private func deliver(_ items: [NSMetadataItem], finished: Bool) {
        guard query != nil else { return }
        var batch: [FileItem] = []
        for item in items where deliveredPaths.count < maxResults {
            if let fileItem = Self.fileItem(from: item), deliveredPaths.insert(fileItem.url.path).inserted {
                batch.append(fileItem)
            }
        }
        if !batch.isEmpty { onResults?(batch) }

        if deliveredPaths.count >= maxResults {
            // 상한에 닿으면 더 모으지 않는다. 완료는 한 번만 알린다.
            let total = deliveredPaths.count
            cancel()
            onFinish?(total, true)
        } else if finished {
            // 처음 모으기가 끝난 뒤에도 실시간 갱신은 이어진다(새로 생긴 파일이 묶음으로 온다).
            onFinish?(deliveredPaths.count, false)
        }
    }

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

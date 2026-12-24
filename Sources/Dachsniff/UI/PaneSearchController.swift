import Foundation
import DachsniffCore

/// 탐색 화면 하나(탭 하나)의 칸 안 검색(⌘F). 검색 막대와 결과 모음을 갖고, Spotlight와 퀵서치 색인에 묻는다.
///
/// - 결과는 경로로 합친다(`SearchResultSet`). Spotlight는 찾는 대로 묶음으로, 색인은 한 번에 온다.
/// - 범위가 이 폴더이고 이름만 찾으면 색인에도 묻는다(`PaneSearchRequest.usesIndex`). 색인이 아직 만들어지는
///   중이었다면 준비가 끝났을 때 한 번 더 묻는다.
/// - 화면은 모른다. 결과나 진행 상태가 바뀌면 `onChange`로 알리고, 붙이는 쪽(`BrowserViewController+Search`)이
///   목록과 상태 줄에 반영한다. 메인 스레드에서만 쓴다.
final class PaneSearchController {
    /// 결과나 진행 상태가 바뀌었을 때. `reset`이면 새 검색이 시작돼 결과를 처음부터 다시 보여야 한다.
    var onChange: ((_ reset: Bool) -> Void)?
    /// 앱 전체의 퀵서치 색인. 없으면 Spotlight만 쓴다.
    var searchIndex: SearchIndexService?

    let bar = SearchBarView()
    /// 지금 보여 주는 검색 조건. nil이면 결과 모드가 아니다(폴더 목록).
    private(set) var request: PaneSearchRequest?
    private(set) var results: SearchResultSet
    /// 결과 모드에 들어가기 전 폴더 목록의 선택. 검색을 닫으면 되돌린다.
    var savedSelection: [URL] = []
    /// Return을 결과보다 먼저 눌렀다. 첫 결과가 오면 목록으로 포커스를 옮긴다.
    var focusesFirstResult = false

    let maxResults: Int
    private let spotlight: SpotlightSearch
    private let loader = DirectoryLoader()
    private var spotlightRunning = false
    private var indexPending = false
    private var indexCancellation: SearchCancellation?
    /// 찾은 결과를 항목으로 바꾸는 일. 새 질의가 시작되면 끊는다.
    private var indexConversion: SearchCancellation?
    private var indexObservation: Observation?
    private var indexWasReady = false
    private var includeHidden = false
    /// 범위 폴더를 가리키는 경로들(연 형태, 읽은 뒤에는 실제 경로도). 범위 폴더 자신을 결과에서 빼고 위치를 짧게 적는 데 쓴다.
    private(set) var scopePaths: [String] = []
    /// 범위 폴더의 실제 경로(색인이 비교하는 형태). 아직 읽지 못했거나 이 Mac 범위면 nil.
    private var canonicalFolder: String?
    /// 실제 경로를 읽는 큐. 답이 없는 폴더(끊긴 네트워크)에서 거듭 검색해도 스레드를 하나만 붙잡는다.
    private let pathQueue = DispatchQueue(label: "Dachsniff.PaneSearch.path", qos: .userInitiated)
    /// 검색이 바뀔 때마다 늘린다. 백그라운드에서 돌아온 옛 결과를 버리는 데 쓴다.
    private var generation = 0

    init(maxResults: Int = 5000) {
        self.maxResults = maxResults
        results = SearchResultSet(limit: maxResults)
        spotlight = SpotlightSearch(maxResults: maxResults)
        spotlight.onResults = { [weak self] items in self?.receive(items, capped: false) }
        spotlight.onFinish = { [weak self] _, capped in
            guard let self else { return }
            self.spotlightRunning = false
            if capped { self.results.markCapped() }
            self.onChange?(false)
        }
    }

    // MARK: - 상태

    var isShowingResults: Bool { request != nil }

    /// Spotlight나 색인에서 아직 결과가 올 수 있는지.
    var isSearching: Bool { spotlightRunning || indexPending }

    var summary: String {
        PaneSearchStatusText.summary(count: results.count, isSearching: isSearching, isCapped: results.isCapped)
    }

    // MARK: - 검색

    /// 새 검색을 시작한다. 앞 결과는 버린다.
    func start(_ request: PaneSearchRequest, includeHidden: Bool) {
        cancelQueries()
        focusesFirstResult = false
        self.request = request
        self.includeHidden = includeHidden
        results = SearchResultSet(limit: maxResults)
        canonicalFolder = nil
        scopePaths = []
        if case .folder(let folder) = request.scope {
            scopePaths = [folder.standardized.path]
            resolve(folder)
        }
        runQueries()
        observeIndex()
        onChange?(true)
    }

    /// 같은 조건으로 다시 묻고 새 항목만 더한다. 사라진 항목은 빼고, 숨김 파일 보기를 껐으면 숨김 항목도 뺀다.
    /// 선택과 스크롤을 지키려고 결과를 비우지 않는다(⌘R, 숨김 파일 설정 변경, 파일 작업 뒤).
    func refresh(includeHidden: Bool) {
        guard request != nil else { return }
        cancelQueries()
        self.includeHidden = includeHidden
        if !includeHidden { results.removeHidden() }
        runQueries()
        prune()
        onChange?(false)
    }

    /// 결과 모드를 끝낸다. 진행 중인 질의를 멈추고 결과를 버린다.
    func stop() {
        cancelQueries()
        indexObservation = nil
        focusesFirstResult = false
        request = nil
        results = SearchResultSet(limit: maxResults)
        scopePaths = []
        canonicalFolder = nil
        bar.statusText = ""
    }

    /// 사라진(지워졌거나 옮겨진) 결과를 백그라운드에서 찾아 뺀다.
    func prune() {
        guard request != nil, results.count > 0 else { return }
        let urls = results.items.map(\.url)
        let current = generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let gone = urls.filter { (try? $0.checkResourceIsReachable()) != true }
            guard !gone.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == current, self.results.remove(gone) > 0 else { return }
                self.onChange?(false)
            }
        }
    }

    /// 작업 결과(복제, 이름 변경, 실행 취소 등)를 결과에 더한다. 검색어와 맞지 않아도 보이게 한다.
    /// 다 읽으면 결과에 있는 URL로 `completion`을 부른다(선택용).
    func add(_ urls: [URL], completion: @escaping ([URL]) -> Void) {
        guard request != nil, !urls.isEmpty else { return }
        let loader = self.loader
        let current = generation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let items = urls.compactMap { loader.item(at: $0) }
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.results.merge(items, ignoringLimit: true)
                self.onChange?(false)
                completion(items.map(\.url))
            }
        }
    }

    // MARK: - 질의

    /// 범위 폴더의 실제 경로를 읽고, 그것을 기다리던 색인 질의를 한다.
    private func resolve(_ folder: URL) {
        pathQueue.async { [weak self] in
            let canonical = SearchIndexService.canonicalPath(folder)
            DispatchQueue.main.async {
                guard let self, self.canonicalFolder == nil, self.request?.scope == .folder(folder) else { return }
                self.canonicalFolder = canonical
                if !self.scopePaths.contains(canonical) {
                    self.scopePaths.append(canonical)
                    // Spotlight가 실제 경로로 먼저 준 범위 폴더 자신을 뺀다.
                    self.results.remove([URL(fileURLWithPath: canonical, isDirectory: true)])
                    self.onChange?(false)
                }
                self.runIndexQuery()
            }
        }
    }

    private func runQueries() {
        guard let request else { return }
        generation += 1
        let spotlightScope: SpotlightSearch.Scope
        switch request.scope {
        case .folder(let folder): spotlightScope = .folder(folder)
        case .thisMac: spotlightScope = .thisMac
        }
        spotlightRunning = request.spotlightQuery.map { spotlight.start(query: $0, scope: spotlightScope) } ?? false
        bar.statusText = spotlightRunning ? "" : "Spotlight 사용 불가"
        runIndexQuery()
    }

    private func runIndexQuery() {
        indexCancellation?.cancel()
        indexConversion?.cancel()
        guard let request, request.usesIndex, let searchIndex, searchIndex.isStarted else {
            indexPending = false
            return
        }
        indexPending = true
        // 실제 경로를 아직 모르면 `resolve`가 읽은 뒤 다시 부른다.
        guard let canonicalFolder,
              let query = request.indexQuery(canonicalFolder: canonicalFolder, includeHidden: includeHidden, limit: maxResults)
        else { return }
        let loader = self.loader
        let current = generation
        let conversion = SearchCancellation()
        indexConversion = conversion
        indexCancellation = searchIndex.search(query) { [weak self] page in
            // 결과마다 종류·생성일 등을 읽어야 하므로 백그라운드에서 항목으로 바꾼다.
            DispatchQueue.global(qos: .userInitiated).async {
                guard let items = loader.items(at: page.hits.map(\.url), isCancelled: { conversion.isCancelled }) else { return }
                DispatchQueue.main.async {
                    guard let self, self.generation == current, !conversion.isCancelled else { return }
                    self.indexPending = false
                    self.receive(items, capped: page.totalCount > page.hits.count)
                }
            }
        }
    }

    private func receive(_ items: [FileItem], capped: Bool) {
        let scope = Set(scopePaths)
        let filtered = items.filter { !scope.contains($0.url.standardized.path) }
        results.merge(filtered, includeHidden: includeHidden)
        if capped { results.markCapped() }
        onChange?(false)
    }

    private func cancelQueries() {
        generation += 1
        spotlight.cancel()
        spotlightRunning = false
        indexCancellation?.cancel()
        indexCancellation = nil
        indexConversion?.cancel()
        indexConversion = nil
        indexPending = false
    }

    /// 색인이 아직 준비 중이었다면, 준비가 끝났을 때 색인에 한 번 더 묻는다(새 항목만 더해진다).
    private func observeIndex() {
        indexObservation = nil
        guard let searchIndex, request?.usesIndex == true else { return }
        indexWasReady = searchIndex.status.state == .ready
        indexObservation = searchIndex.observeStatus { [weak self] status in
            guard let self else { return }
            let ready = status.state == .ready
            defer { self.indexWasReady = ready }
            guard ready, !self.indexWasReady, self.request?.usesIndex == true else { return }
            self.runIndexQuery()
            self.onChange?(false)
        }
    }
}

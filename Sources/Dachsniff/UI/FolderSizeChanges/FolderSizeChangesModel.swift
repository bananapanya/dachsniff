import Foundation
import DachsniffCore

/// 용량 변화 창에 보일 것.
struct FolderSizeChangesContent {
    enum State: Equatable {
        /// 기록이 꺼져 있고 견줄 기록도 없다.
        case off
        /// 색인이 준비되기를 기다린다. 값은 그 진행 상황.
        case preparing(String)
        /// 오늘 처음 기록했다. 내일부터 견줄 수 있다.
        case firstDay
        /// 세는 범위가 바뀌어 지난 기록과 견줄 수 없다. 오늘 새로 기록했다.
        case incomparable
        /// 오늘 기록을 저장하지 못했다. 값은 그 이유.
        case failed(String)
        case changes(FolderSizeChangeReport)
    }

    var state = State.off
    /// 견줄 수 있는 지난 기록(최근 것부터)과 그중 고른 것.
    var entries: [FolderSizeHistoryStore.Entry] = []
    var selected: FolderSizeHistoryStore.Entry?
    var today: CalendarDay
    var isRecording = false
    /// 오늘 기록을 저장하지 못한 이유. 지난 기록과의 비교는 그대로 보인다.
    var saveError: String?
    /// 줄마다, 그리고 전체의 추이. 견준 결과보다 늦게 온다. 다시 견주는 동안에는 앞의 것이 남아 있다.
    var trends: [FolderSizeTrend.Subject: FolderSizeTrend] = [:]
}

/// 용량 변화 창에 보일 것을 정한다. 창이 열려 있고 견줄 기록이 있는 동안만 색인을 켜 둔다. 메인 스레드에서 쓴다.
final class FolderSizeChangesModel {
    typealias Entry = FolderSizeHistoryStore.Entry

    /// 색인이 디스크의 변경을 알기까지 걸리는 시간(초). 방금 지운 폴더가 다시 읽은 목록에 남지 않게 한다.
    private static let refreshDelay: TimeInterval = 1.5

    var onChange: ((FolderSizeChangesContent) -> Void)?
    private(set) var content: FolderSizeChangesContent {
        didSet { onChange?(content) }
    }

    private let history: FolderSizeHistoryService
    private var observations: [Observation] = []
    private var reader: FolderSizeReader?
    private var current: FolderSizeSample?
    /// 추이를 읽는 동안 들고 있는다.
    private var trendLoading: Observation?
    /// 읽어 보니 깨져 있던 기록.
    private var broken: Set<Entry> = []

    init(history: FolderSizeHistoryService) {
        self.history = history
        content = FolderSizeChangesContent(today: history.today, isRecording: history.isEnabled)
        content.state = initialState
    }

    /// 기록을 읽어 보기 전에 보일 것.
    private var initialState: FolderSizeChangesContent.State {
        history.isEnabled ? .preparing(progress) : .off
    }

    // MARK: - 창

    private var isOpen: Bool { !observations.isEmpty }

    /// 창이 열리거나 다시 앞으로 왔을 때 부른다.
    func refresh() {
        if !isOpen {
            observations = [
                history.observe { [weak self] in self?.loadEntries() },
                history.index.observeStatus { [weak self] _ in self?.showProgress() },
            ]
        }
        history.recordIfNeeded()
        loadEntries()
    }

    func close() {
        observations = []
        reader = nil
        current = nil
        trendLoading = nil
        content.trends = [:]
        content.state = initialState
    }

    func select(_ entry: Entry) {
        content.selected = entry
        compare()
    }

    func setRecording(_ isRecording: Bool) {
        history.isEnabled = isRecording
    }

    // MARK: - 기록과 견주기

    private func loadEntries() {
        history.loadEntries { [weak self] in self?.show($0) }
    }

    private func show(_ all: [Entry]) {
        guard isOpen else { return }
        let coverage = history.index.engine.configuration.coverage
        var next = content
        next.today = history.today
        next.isRecording = history.isEnabled
        next.saveError = history.isEnabled ? history.saveError : nil
        let past = all.filter { $0.day < next.today && !broken.contains($0) }
        next.entries = past.filter { $0.coverage == coverage }.reversed()
        if next.selected.map(next.entries.contains) != true {
            next.selected = next.entries.closestToAWeekAgo(from: next.today)
        }
        guard next.selected != nil else {
            reader = nil
            current = nil
            trendLoading = nil
            next.trends = [:]
            let recordedToday = all.contains { $0.day == next.today && $0.coverage == coverage }
            next.state = stateWithoutPast(recordedToday: recordedToday, hasOtherRecords: !past.isEmpty)
            content = next
            return
        }
        // 이미 보이는 것은 새로 견줄 때까지 둔다.
        guard case .changes = next.state else {
            next.state = .preparing(progress)
            content = next
            return readCurrentSizes()
        }
        content = next
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.refreshDelay) { [weak self] in self?.readCurrentSizes() }
    }

    private func stateWithoutPast(recordedToday: Bool, hasOtherRecords: Bool) -> FolderSizeChangesContent.State {
        guard history.isEnabled else { return .off }
        if let error = history.saveError { return .failed(error) }
        guard recordedToday else { return .preparing(progress) }
        return hasOtherRecords ? .incomparable : .firstDay
    }

    private func readCurrentSizes() {
        guard isOpen, content.selected != nil else { return }
        let reader = self.reader ?? FolderSizeReader(index: history.index)
        self.reader = reader
        reader.read { [weak self] sample in
            self?.current = sample
            self?.compare()
        }
    }

    private func compare() {
        guard let entry = content.selected, let current else { return }
        trendLoading = nil
        history.compare(entry, with: current) { [weak self] report in
            guard let self, self.isOpen, self.content.selected == entry else { return }
            if let report {
                self.content.state = .changes(report)
                self.loadTrends(for: report, to: current)
                return
            }
            // 색인하는 범위가 그사이 바뀌었으면 견줄 날부터 다시 고른다. 아니면 깨진 기록이다.
            if entry.coverage == current.coverage { self.broken.insert(entry) }
            self.loadEntries()
        }
    }

    private func loadTrends(for report: FolderSizeChangeReport, to current: FolderSizeSample) {
        trendLoading = history.loadTrends(of: [.everything] + report.rows.map(\.trendSubject), to: current) { [weak self] in
            self?.trendLoading = nil
            self?.content.trends = $0
        }
    }

    // MARK: - 진행 상황

    private func showProgress() {
        if case .preparing = content.state { content.state = .preparing(progress) }
    }

    private var progress: String {
        var status = history.index.status
        // 내렸던 색인을 다시 켜는 중이다.
        if status.state == .stopped { status.state = .idle }
        return IndexStatusText.progressText(status)
    }
}

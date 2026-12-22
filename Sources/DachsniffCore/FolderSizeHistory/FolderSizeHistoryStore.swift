import Foundation

/// 폴더 크기 기록(`FolderSizeSample`)을 하루에 한 파일씩 둔다. 저장 위치는 주입받는다.
///
/// - 파일 이름은 `날짜.범위.sizes`다. 파일을 열지 않고 이름만으로 견줄 수 있는 날을 고른다.
/// - 같은 날에 다시 저장하면 앞의 기록을 대신한다.
/// - 깨진 파일은 없는 것으로 본다. 앞날로 적힌 파일(시계가 틀렸던 때의 것)은 무시한다.
///
/// 어느 스레드에서나 쓸 수 있다. 디스크를 읽고 쓰므로 메인 스레드에서는 부르지 않는다.
public final class FolderSizeHistoryStore {
    /// 기록 하나. 내용은 `sample(for:)`로 읽는다.
    public struct Entry: Hashable {
        public let day: CalendarDay
        /// `FolderSizeSample.coverage`.
        public let coverage: String

        public init(day: CalendarDay, coverage: String) {
            self.day = day
            self.coverage = coverage
        }
    }

    /// 오늘까지 이만큼(일)은 날마다 남긴다.
    static let dailyLimit = 31
    /// 그 앞은 한 주에 하나씩 이만큼(일)까지 남긴다.
    static let weeklyLimit = 365

    private static let fileExtension = "sizes"
    private let directory: URL
    private let timeZone: TimeZone

    /// 폴더는 처음 저장할 때 만든다.
    public init(directory: URL, timeZone: TimeZone = .autoupdatingCurrent) {
        self.directory = directory
        self.timeZone = timeZone
    }

    /// `date`가 며칠의 기록인지.
    public func day(of date: Date) -> CalendarDay {
        CalendarDay(date, timeZone: timeZone)
    }

    // MARK: - 읽기

    /// 오래된 날부터.
    public func entries(now: Date) -> [Entry] {
        let today = day(of: now)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.compactMap(Self.entry(fileName:)).filter { $0.day <= today }.sorted { $0.day < $1.day }
    }

    /// 없거나 깨졌으면 nil.
    public func sample(for entry: Entry) -> FolderSizeSample? {
        guard let data = try? Data(contentsOf: url(for: entry)), let sample = try? FolderSizeSample(compressed: data),
              sample.coverage == entry.coverage else { return nil }
        return sample
    }

    /// `date`와 같은 날에 `coverage`로 남긴 기록이 있는지.
    public func hasSample(on date: Date, coverage: String) -> Bool {
        FileManager.default.fileExists(atPath: url(for: Entry(day: day(of: date), coverage: coverage)).path)
    }

    // MARK: - 쓰기

    public func save(_ sample: FolderSizeSample) throws {
        let entry = Entry(day: day(of: sample.date), coverage: sample.coverage)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try sample.compressed().write(to: url(for: entry), options: .atomic)
        for old in entries(now: sample.date) where old.day == entry.day && old != entry { remove(old) }
    }

    /// 최근 것은 날마다, 그 앞은 한 주에 하나(그 주의 첫 기록)만 남기고 지운다.
    public func prune(now: Date) {
        let today = day(of: now)
        var weeks = Set<String>()
        for entry in entries(now: now) {
            let age = entry.day.days(until: today)
            if age < Self.dailyLimit { continue }
            if age <= Self.weeklyLimit, weeks.insert("\(entry.day.week) \(entry.coverage)").inserted { continue }
            remove(entry)
        }
    }

    private func remove(_ entry: Entry) {
        try? FileManager.default.removeItem(at: url(for: entry))
    }

    // MARK: - 파일 이름

    private func url(for entry: Entry) -> URL {
        directory.appendingPathComponent("\(entry.day.name).\(entry.coverage).\(Self.fileExtension)", isDirectory: false)
    }

    private static func entry(fileName: String) -> Entry? {
        let parts = fileName.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[2] == fileExtension, !parts[1].isEmpty, let day = CalendarDay(name: parts[0]) else { return nil }
        return Entry(day: day, coverage: parts[1])
    }
}

extension Sequence where Element == FolderSizeHistoryStore.Entry {
    /// 처음에 견줄 기록: `today`의 일주일 전에 가장 가까운 것. 거리가 같으면 더 오래된 것.
    public func closestToAWeekAgo(from today: CalendarDay) -> FolderSizeHistoryStore.Entry? {
        self.min {
            let (left, right) = ($0.day.days(until: today), $1.day.days(until: today))
            return (abs(left - 7), -left) < (abs(right - 7), -right)
        }
    }
}

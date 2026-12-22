import Foundation

/// 그룹 보기의 구간 하나. `id`는 같은 구간을 다시 만들 때 같은 값이라 UI가 접힘 상태를 기억하는 데 쓴다.
public struct ItemSection: Equatable {
    public let id: String
    public let title: String
    public let items: [FileItem]

    public init(id: String, title: String, items: [FileItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

/// 항목을 Finder처럼 구간으로 묶는다.
///
/// - 묶지 않으면(`.none`) 구간 하나(제목 없음)이고 `FileItemSorter`의 정렬(폴더 먼저)을 그대로 따른다.
/// - 묶으면 폴더 먼저 규칙은 적용하지 않는다. 구간 안에서 정렬 기준만 따른다(Finder도 그렇다).
/// - 구간 순서는 자연스러운 순서(종류는 가나다순, 날짜는 최근 것부터, 크기는 큰 것부터)이며,
///   묶는 기준과 정렬 키가 같고 정렬 방향이 그 반대이면 뒤집는다. 값이 없는 구간은 항상 맨 뒤.
/// - 날짜 구간은 주입받은 `now`와 `calendar`로 계산한다(테스트가 결정적이도록).
public enum ItemGrouper {
    public static func sections(
        for items: [FileItem],
        grouping: Grouping,
        sortKey: SortKey,
        ascending: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ItemSection] {
        guard !items.isEmpty else { return [] }
        guard grouping != .none else {
            let sorted = FileItemSorter.sorted(items, by: sortKey, ascending: ascending)
            return [ItemSection(id: "all", title: "", items: sorted)]
        }

        var buckets: [String: (bucket: Bucket, items: [FileItem])] = [:]
        var dates = DateBuckets(now: now, calendar: calendar)
        for item in items {
            let bucket = self.bucket(for: item, grouping: grouping, dates: &dates)
            buckets[bucket.id, default: (bucket, [])].items.append(item)
        }

        var ordered = buckets.values.map(\.bucket)
        if grouping == .kind {
            // 종류 이름은 가나다순으로 순위를 매긴다.
            let titles = ordered.filter { !$0.isFallback }.map(\.title)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            ordered = ordered.map { bucket in
                var copy = bucket
                copy.rank = titles.firstIndex(of: bucket.title) ?? 0
                return copy
            }
        }

        let naturalAscending = grouping == .kind
        let flipped = matchingSortKey(for: grouping) == sortKey && ascending != naturalAscending
        ordered.sort { lhs, rhs in
            if lhs.isFallback != rhs.isFallback { return rhs.isFallback }
            return flipped ? lhs.rank > rhs.rank : lhs.rank < rhs.rank
        }

        return ordered.map { bucket in
            let sorted = sortedWithinSection(buckets[bucket.id]?.items ?? [], by: sortKey, ascending: ascending)
            return ItemSection(id: bucket.id, title: bucket.title, items: sorted)
        }
    }

    // MARK: - 구간 계산

    private struct Bucket {
        let id: String
        let title: String
        var rank: Int
        /// 값이 없어 맨 뒤에 두는 구간.
        var isFallback = false
    }

    private static func matchingSortKey(for grouping: Grouping) -> SortKey? {
        switch grouping {
        case .none: return nil
        case .kind: return .kind
        case .modified: return .modified
        case .created: return .created
        case .size: return .size
        }
    }

    private static func bucket(for item: FileItem, grouping: Grouping, dates: inout DateBuckets) -> Bucket {
        switch grouping {
        case .none, .kind:
            guard let kind = item.kind, !kind.isEmpty else {
                return Bucket(id: "kind:", title: "기타", rank: 0, isFallback: true)
            }
            return Bucket(id: "kind:" + kind, title: kind, rank: 0)
        case .modified:
            return dates.bucket(for: item.modifiedAt)
        case .created:
            return dates.bucket(for: item.createdAt)
        case .size:
            return sizeBucket(item.size)
        }
    }

    /// 날짜 구간. 달력 계산은 비싸서 항목마다 하지 않고 구간마다 한 번만 한다.
    private struct DateBuckets {
        private let calendar: Calendar
        private let year: Int
        /// 최근 구간과 그 시작.
        private let recent: [(start: Date, bucket: Bucket)]
        /// 그보다 오래된 달과 해.
        private var older: [(dates: DateInterval, bucket: Bucket)] = []

        init(now: Date, calendar: Calendar) {
            self.calendar = calendar
            year = calendar.component(.year, from: now)
            let today = calendar.startOfDay(for: now)
            func start(_ daysAgo: Int) -> Date {
                calendar.date(byAdding: .day, value: -daysAgo, to: today).map(calendar.startOfDay) ?? today
            }
            // 미래 날짜(시계 어긋남)는 오늘로 본다.
            recent = [
                (today, Bucket(id: "date:today", title: "오늘", rank: 0)),
                (start(1), Bucket(id: "date:yesterday", title: "어제", rank: 1)),
                (start(7), Bucket(id: "date:7days", title: "지난 7일", rank: 2)),
                (start(30), Bucket(id: "date:30days", title: "지난 30일", rank: 3)),
            ]
        }

        mutating func bucket(for date: Date?) -> Bucket {
            guard let date else { return Bucket(id: "date:none", title: "날짜 없음", rank: 0, isFallback: true) }
            if let match = recent.first(where: { date >= $0.start }) { return match.bucket }
            if let match = older.first(where: { $0.dates.start <= date && date < $0.dates.end }) { return match.bucket }

            let parts = calendar.dateComponents([.year, .month], from: date)
            let year = parts.year ?? 0, month = parts.month ?? 0
            let isThisYear = year == self.year
            // 이전 해는 해 단위로 묶는다. 올해의 어느 달보다 뒤에 온다.
            let bucket = isThisYear
                ? Bucket(id: "date:\(year)-\(month)", title: "\(month)월", rank: 4_000_000 - (year * 100 + month))
                : Bucket(id: "date:\(year)", title: "\(year)년", rank: 4_000_000 - year * 100)
            if let dates = calendar.dateInterval(of: isThisYear ? .month : .year, for: date) { older.append((dates, bucket)) }
            return bucket
        }
    }

    /// 크기 구간 경계(바이트, 십진 단위). 경계값은 아래 구간에 속한다.
    static let sizeBounds: [(limit: Int64, title: String)] = [
        (100_000, "100KB 이하"),
        (1_000_000, "1MB 이하"),
        (10_000_000, "10MB 이하"),
        (100_000_000, "100MB 이하"),
        (1_000_000_000, "1GB 이하"),
    ]

    private static func sizeBucket(_ size: Int64?) -> Bucket {
        guard let size else { return Bucket(id: "size:none", title: "크기 없음", rank: 0, isFallback: true) }
        if size <= 0 { return Bucket(id: "size:zero", title: "0바이트", rank: sizeBounds.count + 1) }
        for (position, bound) in sizeBounds.enumerated() where size <= bound.limit {
            // 큰 구간이 먼저 오도록 순위를 거꾸로 매긴다.
            return Bucket(id: "size:\(position)", title: bound.title, rank: sizeBounds.count - position)
        }
        return Bucket(id: "size:over", title: "1GB 초과", rank: 0)
    }

    // MARK: - 구간 안 정렬

    private static func sortedWithinSection(_ items: [FileItem], by key: SortKey, ascending: Bool) -> [FileItem] {
        items.sorted { lhs, rhs in
            let order = compare(lhs, rhs, by: key)
            if order == .orderedSame {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
    }

    /// `FileItemSorter`의 비교와 같은 규칙. 그쪽은 폴더 먼저가 고정이라 재사용할 수 없다.
    private static func compare(_ lhs: FileItem, _ rhs: FileItem, by key: SortKey) -> ComparisonResult {
        switch key {
        case .name: return lhs.name.localizedStandardCompare(rhs.name)
        case .modified: return order(lhs.modifiedAt ?? .distantPast, rhs.modifiedAt ?? .distantPast)
        case .created: return order(lhs.createdAt ?? .distantPast, rhs.createdAt ?? .distantPast)
        case .size: return order(lhs.size ?? -1, rhs.size ?? -1)
        case .kind: return (lhs.kind ?? "").localizedStandardCompare(rhs.kind ?? "")
        }
    }

    private static func order<T: Comparable>(_ lhs: T, _ rhs: T) -> ComparisonResult {
        lhs < rhs ? .orderedAscending : (lhs > rhs ? .orderedDescending : .orderedSame)
    }
}

import Foundation

/// 기록이 있는 날마다의 크기(오래된 날부터, 마지막은 지금). 언제부터 커졌는지 보인다.
///
/// 값의 뜻은 `FolderSizeChangeReport`와 같다. 어느 날부터 지금까지의 차이는 그날과 견준 표의 변화와 같다.
/// - 그날 기록에 없는 폴더는 없었거나 기록하는 크기보다 작았던 것이므로 0이다.
/// - 그날 읽지 못한 폴더와 그 안의 폴더는 크기를 모르므로 그날의 점이 없다.
/// - 읽지 못한 폴더를 담은 폴더는 표처럼 그 안의 변화를 0으로 본다. 곧 그 폴더가 그날에도 지금 크기였다고 친다.
///   시동 디스크에는 늘 읽지 못하는 폴더가 있어, 그런 날을 모두 빼면 전체의 점이 하나도 남지 않는다.
/// - 다만 다음에 읽힌 크기가 지금과 `FolderSizeChangeReport.minimumChange` 넘게 다르면 그 가정이 틀린 것이고,
///   그대로 두면 없던 오르내림이 생기므로 그날의 점을 뺀다.
public struct FolderSizeTrend: Equatable {
    /// 무엇의 크기인지.
    public enum Subject: Hashable {
        /// 기록한 폴더 전체.
        case everything
        /// `separateFolders`의 몫을 뺀 폴더(`FolderSizeChangeReport.Row`).
        case folder(String, separateFolders: [String])
    }

    public struct Point: Equatable {
        public let day: CalendarDay
        public let size: Int64

        public init(day: CalendarDay, size: Int64) {
            self.day = day
            self.size = size
        }
    }

    public let points: [Point]

    public init(points: [Point]) {
        self.points = points
    }

    public func point(on day: CalendarDay) -> Point? {
        points.first { $0.day == day }
    }

    /// 바로 앞의 기록. `point`가 첫 기록이거나 이 추이의 것이 아니면 nil.
    public func previous(of point: Point) -> Point? {
        points.firstIndex(of: point).flatMap { $0 > 0 ? points[$0 - 1] : nil }
    }
}

extension FolderSizeChangeReport.Row {
    public var trendSubject: FolderSizeTrend.Subject {
        .folder(path, separateFolders: separateFolders)
    }
}

extension FolderSizeHistoryStore {
    /// `current`까지의 추이. 센 범위가 같은 기록만 쓰고, 깨진 기록은 건너뛴다. `current`와 같은 날의 기록은 `current`로 대신한다.
    ///
    /// 기록 하나를 푸는 일이 무거워 `subjects`가 많아도 한 번씩만 풀고, 푼 것은 바로 버린다. 백그라운드에서 부른다.
    /// - Returns: `isCancelled`가 참이 되면 nil.
    public func trends(
        of subjects: [FolderSizeTrend.Subject], to current: FolderSizeSample, isCancelled: () -> Bool = { false }
    ) -> [FolderSizeTrend.Subject: FolderSizeTrend]? {
        let today = day(of: current.date)
        var builder = FolderSizeTrendBuilder(subjects: subjects, current: current)
        for entry in entries(now: current.date) where entry.coverage == current.coverage && entry.day < today {
            if isCancelled() { return nil }
            // 압축을 풀고 JSON을 읽으며 생긴 임시 객체가 끝까지 쌓이지 않게 한다.
            autoreleasepool {
                if let sample = sample(for: entry) { builder.add(sample, on: entry.day) }
            }
        }
        return isCancelled() ? nil : builder.finish(on: today)
    }
}

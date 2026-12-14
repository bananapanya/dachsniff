import Testing
import Foundation
@testable import DachsniffCore

@Suite struct OperationProgressFormatterTests {
    @Test func byteStrings() {
        #expect(OperationProgressFormatter.byteString(0) == "0바이트")
        #expect(OperationProgressFormatter.byteString(999) == "999바이트")
        #expect(OperationProgressFormatter.byteString(1_000) == "1KB")
        #expect(OperationProgressFormatter.byteString(1_234) == "1.2KB")
        #expect(OperationProgressFormatter.byteString(12_345_678) == "12MB")
        #expect(OperationProgressFormatter.byteString(1_200_000_000) == "1.2GB")
        #expect(OperationProgressFormatter.byteString(3_400_000_000) == "3.4GB")
        #expect(OperationProgressFormatter.byteString(2_500_000_000_000) == "2.5TB")
    }

    @Test func roundingNeverShowsThousand() {
        #expect(OperationProgressFormatter.byteString(999_900) == "1MB")
        #expect(OperationProgressFormatter.byteString(999_999_999) == "1GB")
    }

    @Test func amounts() {
        var progress = FileOperationProgress()
        #expect(OperationProgressFormatter.amountsText(progress) == "")

        progress.totalBytes = 3_400_000_000
        progress.completedBytes = 1_200_000_000
        progress.totalItems = 40
        progress.completedItems = 12
        #expect(OperationProgressFormatter.amountsText(progress) == "1.2GB / 3.4GB · 항목 12/40")

        // 항목이 하나뿐이면 "항목 1/1"은 군더더기다.
        progress.totalItems = 1
        progress.completedItems = 0
        #expect(OperationProgressFormatter.amountsText(progress) == "1.2GB / 3.4GB")
    }

    @Test func amountsWithoutBytesOrTotals() {
        var progress = FileOperationProgress()
        progress.totalItems = 10
        progress.completedItems = 3
        #expect(OperationProgressFormatter.amountsText(progress) == "항목 3/10")

        progress.totalItems = nil
        #expect(OperationProgressFormatter.amountsText(progress) == "항목 3")

        progress.totalBytes = 0
        progress.completedItems = 0
        #expect(OperationProgressFormatter.amountsText(progress) == "")
    }

    @Test func remaining() {
        #expect(OperationProgressFormatter.remainingText(0.4) == "1초 미만 남음")
        #expect(OperationProgressFormatter.remainingText(42) == "약 42초 남음")
        #expect(OperationProgressFormatter.remainingText(90) == "약 2분 남음")
        #expect(OperationProgressFormatter.remainingText(59.6) == "약 1분 남음")
        #expect(OperationProgressFormatter.remainingText(3_600) == "약 1시간 남음")
        #expect(OperationProgressFormatter.remainingText(4_800) == "약 1시간 20분 남음")
        #expect(OperationProgressFormatter.remainingText(7_190) == "약 2시간 남음")
        #expect(OperationProgressFormatter.remainingText(90_000) == "하루 이상 남음")
    }
}

@Suite struct RemainingTimeEstimatorTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func progress(bytes: Int64, of total: Int64) -> FileOperationProgress {
        var progress = FileOperationProgress()
        progress.completedBytes = bytes
        progress.totalBytes = total
        return progress
    }

    /// 초당 10MB로 `seconds`초 동안 진행한 추정기.
    private func steady(seconds: Int, total: Int64 = 1_000_000_000) -> (RemainingTimeEstimator, FileOperationProgress) {
        var estimator = RemainingTimeEstimator()
        var current = progress(bytes: 0, of: total)
        for second in 0...seconds {
            current = progress(bytes: Int64(second) * 10_000_000, of: total)
            estimator.record(current, state: .running, at: start.addingTimeInterval(Double(second)))
        }
        return (estimator, current)
    }

    @Test func unknownDuringWarmUp() {
        let (estimator, current) = steady(seconds: 1)
        #expect(estimator.remaining(for: current) == nil)
    }

    @Test func steadyRate() throws {
        let (estimator, current) = steady(seconds: 10)
        let remaining = try #require(estimator.remaining(for: current))
        // 900MB 남았고 초당 10MB: 90초.
        #expect(abs(remaining - 90) < 0.5)
    }

    @Test func smoothingDampsASpike() throws {
        var (estimator, current) = steady(seconds: 10)
        // 한 번 갑자기 10배 빨라져도 추정이 그만큼 흔들리지 않는다.
        current = progress(bytes: current.completedBytes + 100_000_000, of: 1_000_000_000)
        estimator.record(current, state: .running, at: start.addingTimeInterval(11))
        let remaining = try #require(estimator.remaining(for: current))
        let exact = Double(1_000_000_000 - current.completedBytes) / 100_000_000
        #expect(remaining > exact * 3)
    }

    @Test func pausedTimeIsNotCountedAsSlowness() throws {
        var (estimator, current) = steady(seconds: 10)
        estimator.record(current, state: .paused, at: start.addingTimeInterval(11))
        // 5분 쉬었다 재개: 첫 표본은 기준점일 뿐 속도로 세지 않는다.
        estimator.record(current, state: .running, at: start.addingTimeInterval(311))
        current = progress(bytes: current.completedBytes + 10_000_000, of: 1_000_000_000)
        estimator.record(current, state: .running, at: start.addingTimeInterval(312))
        let remaining = try #require(estimator.remaining(for: current))
        #expect(abs(remaining - 89) < 1)
    }

    @Test func fallsBackToItemsAndRestartsWhenUnitChanges() throws {
        var estimator = RemainingTimeEstimator()
        var current = FileOperationProgress()
        current.totalItems = 100
        for second in 0...5 {
            current.completedItems = second * 2
            estimator.record(current, state: .running, at: start.addingTimeInterval(Double(second)))
        }
        let byItems = try #require(estimator.remaining(for: current))
        #expect(abs(byItems - 45) < 0.5)

        // 미리 세기가 끝나 바이트 총량을 알게 되면 다시 잰다.
        current.totalBytes = 1_000
        current.completedBytes = 100
        estimator.record(current, state: .running, at: start.addingTimeInterval(6))
        #expect(estimator.remaining(for: current) == nil)
    }

    @Test func noTotalMeansNoEstimate() {
        var estimator = RemainingTimeEstimator()
        let current = FileOperationProgress()
        for second in 0...5 {
            estimator.record(current, state: .running, at: start.addingTimeInterval(Double(second)))
        }
        #expect(estimator.remaining(for: current) == nil)
    }

    @Test func stalledOperationHasNoEstimate() {
        var estimator = RemainingTimeEstimator()
        let current = progress(bytes: 0, of: 1_000)
        for second in 0...5 {
            estimator.record(current, state: .running, at: start.addingTimeInterval(Double(second)))
        }
        #expect(estimator.remaining(for: current) == nil)
    }
}

/// #expect 안에서 값을 바꾸는 호출을 쓸 수 있게 참조 타입으로 감싼다. 시각은 시작점부터의 초.
private final class VisibilityProbe {
    private var visibility = ProgressWindowVisibility()
    private let origin = Date(timeIntervalSinceReferenceDate: 5_000)

    @discardableResult
    func update(_ seconds: Double, busy: Bool) -> Bool {
        visibility.update(isBusy: busy, now: origin.addingTimeInterval(seconds))
    }

    func dismiss() { visibility.dismiss() }

    func wait(at seconds: Double) -> Double? {
        visibility.nextEvaluation(now: origin.addingTimeInterval(seconds))
    }
}

@Suite struct ProgressWindowVisibilityTests {
    @Test func instantOperationNeverShows() {
        let probe = VisibilityProbe()
        #expect(!probe.update(0, busy: true))
        #expect(!probe.update(0.3, busy: true))
        #expect(!probe.update(0.4, busy: false))
        // 곧 이어진 다음 작업도 처음부터 다시 센다.
        #expect(!probe.update(0.6, busy: true))
        #expect(!probe.update(1.0, busy: true))
        #expect(probe.update(1.2, busy: true))
    }

    @Test func showsAfterDelayEvenWithoutNewNotifications() throws {
        let probe = VisibilityProbe()
        probe.update(0, busy: true)
        let wait = try #require(probe.wait(at: 0.2))
        #expect(abs(wait - 0.3) < 0.001)
        #expect(probe.update(0.5, busy: true))
        #expect(probe.wait(at: 0.6) == nil)
    }

    @Test func hidesShortlyAfterQueueEmpties() {
        let probe = VisibilityProbe()
        probe.update(0, busy: true)
        probe.update(0.6, busy: true)
        #expect(probe.update(10, busy: false))
        #expect(probe.wait(at: 10.4) != nil)
        #expect(probe.update(10.9, busy: false))
        #expect(!probe.update(11, busy: false))
        #expect(probe.wait(at: 12) == nil)
    }

    @Test func nextOperationWithinHideDelayKeepsWindow() {
        let probe = VisibilityProbe()
        probe.update(0, busy: true)
        probe.update(1, busy: true)
        probe.update(2, busy: false)
        #expect(probe.update(2.3, busy: true))
        // 새로 바빠졌으니 숨김 시계는 멈췄다.
        #expect(probe.update(5, busy: true))
        #expect(probe.wait(at: 5) == nil)
    }

    @Test func dismissedWindowStaysHiddenUntilQueueEmpties() {
        let probe = VisibilityProbe()
        probe.update(0, busy: true)
        probe.update(1, busy: true)
        probe.dismiss()
        #expect(!probe.update(5, busy: true))
        #expect(probe.wait(at: 5) == nil)

        probe.update(6, busy: false)
        probe.update(7, busy: true)
        #expect(probe.update(7.6, busy: true))
    }
}

@Suite struct OperationRowModelTests {
    private func model(
        _ state: FileOperationSnapshot.State,
        configure: (inout FileOperationProgress) -> Void = { _ in },
        remaining: TimeInterval? = nil
    ) -> OperationRowModel {
        var progress = FileOperationProgress()
        configure(&progress)
        return OperationRowModel(id: UUID(), title: "“a” 복사 중", state: state, progress: progress, remainingSeconds: remaining)
    }

    @Test func runningDetail() {
        let running = model(.running, configure: {
            $0.totalBytes = 3_400_000_000
            $0.completedBytes = 1_200_000_000
            $0.totalItems = 40
            $0.completedItems = 12
            $0.currentItem = URL(fileURLWithPath: "/tmp/x/영상.mov")
        }, remaining: 180)
        #expect(running.detailText == "1.2GB / 3.4GB · 항목 12/40 · 약 3분 남음")
        #expect(running.currentItemName == "영상.mov")
        guard case .determinate(let fraction) = running.barMode else {
            Issue.record("determinate여야 한다")
            return
        }
        #expect(abs(fraction - 1.2 / 3.4) < 0.001)
    }

    @Test func statesWithoutProgress() {
        #expect(model(.pending).detailText == "대기 중")
        #expect(model(.pending).barMode == .determinate(0))
        #expect(model(.waitingForConflict).detailText == "사용자 확인 대기 중")
        #expect(model(.cancelling).detailText == "취소 중")
        #expect(model(.running).detailText == "준비 중")
        #expect(model(.running).barMode == .indeterminate(isAnimating: true))
        #expect(model(.paused).detailText == "일시 정지됨")
        #expect(model(.paused).barMode == .indeterminate(isAnimating: false))
    }

    @Test func pausedKeepsAmounts() {
        let paused = model(.paused, configure: { $0.totalBytes = 2_000; $0.completedBytes = 1_000 })
        #expect(paused.detailText == "일시 정지됨 · 1KB / 2KB")
        #expect(paused.isPaused)
    }

    @Test func buttonAvailability() {
        #expect(model(.running).canTogglePause)
        #expect(model(.paused).canTogglePause)
        #expect(!model(.pending).canTogglePause)
        #expect(!model(.waitingForConflict).canTogglePause)
        #expect(!model(.cancelling).canTogglePause)
        #expect(model(.pending).canCancel)
        #expect(!model(.cancelling).canCancel)
        #expect(model(.pending).currentItemName == nil)
    }

    @Test func buildsFromSnapshot() {
        let folder = URL(fileURLWithPath: "/tmp/dest")
        let snapshot = FileOperationSnapshot(
            id: FileOperationID(),
            operation: .copy([URL(fileURLWithPath: "/tmp/a.txt")], to: folder),
            state: .running,
            progress: FileOperationProgress()
        )
        let row = OperationRowModel(snapshot: snapshot, remainingSeconds: 5)
        #expect(row.id == AnyHashable(snapshot.id))
        #expect(row.title == snapshot.title)
        #expect(row.detailText == "약 5초 남음")
    }
}

@Suite struct ConflictPromptModelTests {
    private let date = Date(timeIntervalSinceReferenceDate: 100_000)

    private func item(_ path: String, dir: Bool = false, size: Int64? = nil, modified: Date? = nil) -> ConflictPromptModel.Item {
        .init(url: URL(fileURLWithPath: path), isDirectory: dir, size: dir ? nil : size, modified: modified)
    }

    private func model(source: ConflictPromptModel.Item, existing: ConflictPromptModel.Item, canMerge: Bool = false, canReplace: Bool = true) -> ConflictPromptModel {
        ConflictPromptModel(kind: .copy, source: source, existing: existing, canMerge: canMerge, canReplace: canReplace)
    }

    @Test func messageNamesItemAndFolder() {
        let prompt = model(source: item("/a/보고서.txt"), existing: item("/dest/문서/보고서.txt"))
        #expect(prompt.message == "“보고서.txt” 항목이 “문서” 폴더에 이미 있습니다.")
    }

    @Test func newerAndLargerSides() {
        let prompt = model(
            source: item("/a/x", size: 500, modified: date.addingTimeInterval(60)),
            existing: item("/b/x", size: 900, modified: date)
        )
        #expect(prompt.newerSide == .source)
        #expect(prompt.largerSide == .existing)
    }

    @Test func nothingToCompareWhenEqualOrUnknown() {
        let same = model(
            source: item("/a/x", size: 5, modified: date),
            existing: item("/b/x", size: 5, modified: date.addingTimeInterval(0.4))
        )
        #expect(same.newerSide == nil)
        #expect(same.largerSide == nil)

        let folders = model(source: item("/a/d", dir: true, modified: date), existing: item("/b/d", dir: true), canMerge: true)
        #expect(folders.newerSide == nil)
        #expect(folders.largerSide == nil)
    }

    @Test func actionsFollowWhatTheConflictAllows() {
        let file = model(source: item("/a/x"), existing: item("/b/x"))
        #expect(file.availableActions == [.keepBoth, .skip, .replace, .stop])
        #expect(file.informativeText.contains("기존 항목을 휴지통으로"))
        #expect(file.informativeText.contains("영구 삭제 전에 다시 확인"))

        let folders = model(source: item("/a/d", dir: true), existing: item("/b/d", dir: true), canMerge: true)
        #expect(folders.availableActions == [.keepBoth, .skip, .merge, .replace, .stop])
        #expect(folders.informativeText.contains("기존 폴더를 휴지통으로"))

        let inside = model(source: item("/a/d", dir: true), existing: item("/b/d", dir: true), canMerge: true, canReplace: false)
        #expect(!inside.availableActions.contains(.replace))
        #expect(inside.informativeText.contains("대치할 수 없습니다"))
    }

    @Test func buttonTitles() {
        let titles = [ConflictAction.replace, .skip, .keepBoth, .merge, .stop].map(ConflictPromptModel.buttonTitle)
        #expect(titles == ["대치", "건너뛰기", "둘 다 유지", "병합", "중단"])
    }

    @Test func buildsFromRealConflict() throws {
        let sandbox = try FileOperationSandbox()
        let source = try sandbox.file("src/a.txt", "새것!")
        let existing = try sandbox.file("dest/a.txt", "헌것")
        let prompt = ConflictPromptModel(FileConflict(kind: .copy, source: source, existing: existing))
        #expect(prompt.itemName == "a.txt")
        #expect(prompt.destinationFolderName == "dest")
        #expect(prompt.source.size == Int64(Data("새것!".utf8).count))
        #expect(prompt.largerSide == .source)
        #expect(!prompt.canMerge)
        #expect(prompt.canReplace)
    }
}

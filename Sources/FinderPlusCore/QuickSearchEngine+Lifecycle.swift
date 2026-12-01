import Foundation

// MARK: - 시작과 끝

extension QuickSearchEngine {
    /// 스냅샷이 쓸 만하면 읽고 그 이후 변경만 재생한다. 아니면 처음부터 색인한다. 바로 돌아온다.
    public func start() {
        workQueue.async { [self] in
            guard case .idle = status.state, !isStopping else { return }
            if !startFromSnapshot() {
                rebuild()
            }
            scheduleAutosave()
        }
    }

    /// 감시를 멈추고(색인 중이면 취소하고) 스냅샷을 저장한다. 바뀐 것이 없으면 저장하지 않는다.
    ///
    /// 색인 중이면 색인을 바로 멈추므로 곧 돌아온다. 그래도 `timeout`초 안에 못 끝나면(디스크가 멈춘 경우 등)
    /// 기다리지 않고 돌아온다. 남은 정리는 작업 큐에서 이어서 하고, 스냅샷은 마지막으로 저장한 것이 남는다.
    public func stop(saveSnapshot: Bool = true, timeout: TimeInterval = 3) {
        markStopping()
        currentBuilder?.cancel()
        retryBuilder?.cancel()
        volumes.cancelAll()
        let finished = DispatchSemaphore(value: 0)
        workQueue.async { [self] in
            stream?.stop()
            stream = nil
            autosaveTimer?.cancel()
            autosaveTimer = nil
            if saveSnapshot, index.changeCount != savedChangeCount { saveNow() }
            updateStatus {
                $0.state = .stopped
                $0.volumeRoots = []
                $0.scanningVolumes = [:]
            }
            finished.signal()
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            updateStatus { $0.state = .stopped }
        }
    }

    /// 지금 스냅샷을 저장한다. 색인 중이면 저장하지 않는다(반쪽 인덱스를 남기지 않기 위해).
    public func saveSnapshot() {
        workQueue.sync { saveNow() }
    }

    // MARK: - 스냅샷

    private func startFromSnapshot() -> Bool {
        guard let url = configuration.snapshotURL else { return false }
        updateStatus { $0.state = .loading }
        do {
            let (loaded, info) = try IndexSnapshot.load(from: url)
            try IndexSnapshot.validate(
                info, roots: roots, eventDatabaseUUIDs: currentDatabaseUUIDs(),
                configurationTag: configuration.tag, maxAge: configuration.maxSnapshotAge
            )
            pruneVolumeRoots(in: loaded)
            publish(index: loaded)
            savedChangeCount = loaded.changeCount
            updateStatus {
                $0.loadedFromSnapshot = true
                $0.snapshotRejection = nil
                $0.lastEventID = info.lastEventID
                $0.permissionDeniedCount = info.permissionDeniedCount
                $0.deniedPaths = info.deniedPaths
            }
            beginWatching(since: info.lastEventID, index: loaded)
            retryPendingDirectories(info.pendingDirectories, in: loaded)
            return true
        } catch {
            let reason = error as? IndexSnapshotError ?? .malformed
            updateStatus {
                $0.loadedFromSnapshot = false
                $0.snapshotRejection = reason == .notFound ? nil : reason
            }
            return false
        }
    }

    /// 스냅샷에 든 기본 루트 밖의 루트(저장할 때 색인돼 있던 볼륨 루트)를 지운다. 그 볼륨이 아직 연결돼 있는지,
    /// 그동안 바뀌었는지(FSEvents 기록이 없을 수 있다) 모르므로 믿지 않고, 앱이 `setVolumeRoots`를 다시 부르면 새로 훑는다.
    ///
    /// 저장할 때 빼지 않고 읽은 뒤 지우는 까닭: 저장은 저장소 배열을 읽기 잠금 아래에서 복사 없이 그대로 쓴다.
    /// 볼륨 부분만 빼려면 수백 MB짜리 배열을 걸러 복사하거나(메모리 두 배) 쓰기 잠금으로 지웠다 되살려야 한다(검색이 멈춘다).
    /// 읽은 뒤에는 아직 아무도 보지 않는 인덱스에서 볼륨 항목 수만큼만 지우면 되고, 파일 형식도 그대로다.
    /// 대신 볼륨이 붙어 있는 동안 저장한 파일은 그만큼 크다.
    private func pruneVolumeRoots(in index: FileIndex) {
        let base = Set(roots)
        let stale = index.rootPaths.filter { !base.contains($0) }
        guard !stale.isEmpty else { return }
        index.write { store in
            for id in store.roots where !base.contains(store.name(of: id)) {
                store.removeSubtree(id)
            }
        }
    }

    func currentDatabaseUUIDs() -> [String: String] {
        var result: [String: String] = [:]
        for root in roots {
            result[root] = FileEventStream.eventDatabaseUUID(forPath: root)
        }
        return result
    }

    func saveNow() {
        guard let url = configuration.snapshotURL, let updater else { return }
        let index = self.index
        guard updater.index === index else { return }
        if index.garbageBytes > index.memoryUsage / 8 {
            index.compact()
        }
        let current = status
        let info = IndexSnapshotInfo(
            lastEventID: updater.lastEventID, roots: roots, eventDatabaseUUIDs: currentDatabaseUUIDs(),
            configurationTag: configuration.tag, pendingDirectories: basePendingDirectories(),
            permissionDeniedCount: current.permissionDeniedCount, deniedPaths: current.deniedPaths
        )
        do {
            try IndexSnapshot.save(index, info: info, to: url)
            savedChangeCount = index.changeCount
            updateStatus { $0.lastSaveError = nil }
        } catch {
            updateStatus { $0.lastSaveError = error.localizedDescription }
        }
    }

    /// 다음 시작 때 다시 읽어 볼 막힌 폴더. 볼륨 루트 아래 것은 뺀다(볼륨 루트는 스냅샷에서 되살리지 않는다).
    private func basePendingDirectories() -> [String] {
        let volumeRoots = volumes.active
        return blocked.all.filter { path in
            !volumeRoots.contains { CanonicalPath.isSameOrDescendant(path, of: $0) }
        }
    }

    private func scheduleAutosave() {
        guard let interval = configuration.autosaveInterval, configuration.snapshotURL != nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: workQueue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in
            guard let self, self.index.changeCount != self.savedChangeCount else { return }
            self.saveNow()
        }
        timer.resume()
        autosaveTimer = timer
    }

    // MARK: - 색인

    /// 새 인덱스로 처음부터 색인한다. 처음이면 색인하는 동안의 인덱스를 바로 검색에 쓰고,
    /// 이미 쓰던 인덱스가 있으면 끝날 때까지 옛것을 쓴다. 작업 큐에서 부른다.
    func rebuild() {
        stream?.stop()
        stream = nil
        updater = nil
        suspendVolumeRoots()
        let startEventID = FileEventStream.currentEventID
        let fresh = FileIndex()
        let replacing = index.count > 0
        if !replacing { publish(index: fresh) }
        let builder = IndexBuilder(
            index: fresh, exclusions: configuration.exclusions, crossesVolumes: configuration.crossesVolumes
        )
        builder.qualityOfService = configuration.indexingQualityOfService
        builder.blockedDirectories = blocked
        builder.lister = directoryLister
        builder.onLateDirectory = { [weak self] late in self?.lateDirectoryFinished(late) }
        guard !isStopping else { return }
        setBuilder(builder)
        updateStatus {
            $0.state = .building(IndexBuilder.Progress())
            $0.loadedFromSnapshot = false
        }
        let report = builder.build(roots: roots) { [weak self] progress in
            self?.updateStatus { $0.state = .building(progress) }
        }
        setBuilder(nil)
        guard !report.cancelled else { return }
        let endEventID = FileEventStream.currentEventID
        fresh.compact()
        publish(index: fresh)
        updateStatus {
            $0.permissionDeniedCount = report.progress.permissionDenied
            $0.deniedPaths = report.deniedPaths
            $0.setBlocked(blocked.all)
            $0.lastBuildDuration = report.elapsed
            $0.lastEventID = startEventID
        }
        beginWatching(since: startEventID, index: fresh, coveredThrough: endEventID)
        saveNow()
    }

    // MARK: - 감시

    private func beginWatching(since eventID: UInt64, index: FileIndex, coveredThrough: UInt64 = 0) {
        updater = IndexUpdater(
            index: index, exclusions: configuration.exclusions,
            crossesVolumes: configuration.crossesVolumes, lastEventID: eventID,
            blocked: blocked, onLateDirectory: { [weak self] late in self?.lateDirectoryFinished(late) }
        )
        updater?.builder.lister = directoryLister
        updater?.coveredThroughEventID = coveredThrough
        // 큰 다시 훑기 때문에 다시 색인한 지 얼마 안 됐으면 이번에는 폴더별로 맞춘다(다시 색인이 되풀이되지 않게).
        if let last = lastLargeRescanRebuild, Date().timeIntervalSince(last) < 600 {
            updater?.allowsRebuildForLargeRescans = false
        }
        updater?.onUnblocked = { [weak self] path in
            self?.workQueue.async { self?.rescanUnblocked(path) }
        }
        updateStatus { $0.state = .catchingUp }
        // 기다리던 볼륨 루트 요청(시작 전, 색인 중에 온 것)을 이제 적용한다. 스트림은 아래에서 그 경로까지 감시한다.
        applyVolumeRoots(restartingStream: false)
        let options = FileEventStream.Options(latency: configuration.eventLatency, sinceEventID: eventID)
        let newStream = FileEventStream(paths: watchedPaths, options: options, queue: workQueue) { [weak self] events in
            self?.handle(events)
        }
        if newStream.start() {
            stream = newStream
        } else {
            // 감시를 시작하지 못해도 검색은 된다. 실시간 반영만 빠진다.
            updateStatus { $0.state = .ready }
        }
    }

    /// 열기를 기다리던 폴더의 읽기가 끝났다(허용됐거나 거부됐다). 상태를 고치고 스냅샷을 저장한다.
    func lateDirectoryFinished(_ late: IndexBuilder.LateDirectory) {
        workQueue.async { [self] in
            updateStatus {
                $0.setBlocked(blocked.all)
                if late.denied {
                    $0.permissionDeniedCount += 1
                    if $0.deniedPaths.count < IndexBuilder.deniedPathLimit { $0.deniedPaths.append(late.path) }
                }
            }
            if late.entries > 0 { scheduleSave() }
        }
    }

    /// 갱신 중 멈췄던 경로가 열렸다. 그 폴더를 다시 읽는다.
    private func rescanUnblocked(_ path: String) {
        guard let updater, !isStopping else { return }
        var outcome = IndexUpdater.Outcome()
        updater.rescan(path, outcome: &outcome)
        updateStatus { $0.setBlocked(blocked.all) }
    }

    func handle(_ events: [FileEvent]) {
        guard let updater, !isStopping else { return }
        let outcome = updater.apply(deferVolumeEvents(events))
        if outcome.needsRebuild {
            if outcome.rebuildForLargeRescan { lastLargeRescanRebuild = Date() }
            // 스트림 콜백 안에서 그 스트림을 해제하지 않도록 다음 블록에서 다시 색인한다.
            self.updater = nil
            workQueue.async { [weak self] in self?.rebuild() }
            return
        }
        applyVolumeOutcome(outcome)
        updateStatus {
            $0.lastEventID = updater.lastEventID
            $0.setBlocked(blocked.all)
            if outcome.historyDone, $0.state == .catchingUp { $0.state = .ready }
        }
    }
}

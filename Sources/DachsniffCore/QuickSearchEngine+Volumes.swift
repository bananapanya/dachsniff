import Foundation
import os

// MARK: - 볼륨 루트(외장·네트워크 볼륨)

extension QuickSearchEngine {
    /// 기본 루트와 따로 색인할 볼륨 루트를 통째로 정한다(선언형). 엔진이 지금 목록과 비교해 새 루트는 지금 쓰는
    /// 인덱스에 색인해 넣고(채우는 동안에도 검색된다), 빠진 루트는 색인을 멈추고 인덱스에서 뺀다. 바로 돌아온다.
    ///
    /// - 볼륨이 연결되거나 해제될 때마다 연결된 볼륨 전체 목록으로 부르면 된다. 같은 목록이면 아무 일도 없다.
    /// - 경로는 실제 경로로 정리한다(백그라운드에서. 응답 없는 볼륨에서 부른 스레드가 멈추지 않게).
    ///   기본 루트와 같거나 그 위인 경로(`/` 등)는 무시한다. 제외 경로(`/Volumes`) 안이어도 루트 자신은 색인한다.
    /// - 볼륨 루트는 스냅샷 지문(`tag`)에 들지 않고 스냅샷에서 되살리지 않는다. 다시 켠 뒤 이것을 다시 부르면 다시 훑는다.
    /// - `start()` 전이나 첫 색인·스냅샷 읽기 중에 부르면 기억해 두었다가 인덱스가 준비되면 적용한다. `stop()` 뒤에는 무시한다.
    public func setVolumeRoots(_ paths: [String]) {
        guard !isStopping else { return }
        let requested = paths.map(CanonicalPath.trimmed).filter { !$0.isEmpty }
        let generation = volumes.request(requested)
        let quality = DispatchQoS(configuration.indexingQualityOfService).qosClass
        DispatchQueue.global(qos: quality).async { [weak self] in
            let resolved = requested.map(CanonicalPath.resolve)
            guard let self, self.volumes.resolve(resolved, generation: generation) else { return }
            self.workQueue.async { self.applyVolumeRoots() }
        }
    }

    /// 볼륨을 꺼내기(해제) 직전에 부른다. 그 루트의 색인을 취소하고 인덱스에서 빼며, 그 볼륨을 읽던 작업자 스레드가
    /// 끝나기를 최대 `timeout`초 기다린다. 이 엔진이 더는 그 볼륨을 건드리지 않음을 확인했으면 true.
    ///
    /// - 요청 목록에서도 빠진다. 다시 색인하려면 `setVolumeRoots`에 다시 넣는다.
    /// - false면 아직 정리 중이다: 작업 큐가 다른 일(스냅샷 저장 등)로 바쁘거나, 작업자가 시스템 호출 안에서 멈췄다
    ///   (응답 없는 네트워크 볼륨, 개인정보 보호 동의 대기). 멈춘 호출은 끊을 수 없으므로 그 스레드가 볼륨을 잡고 있을
    ///   수 있다. 정리는 뒤에서 이어지므로 꺼내기를 그대로 해도 된다(실패하면 볼륨이 사용 중이라는 오류가 난다).
    /// - 기다리므로 메인 스레드에서는 `timeout`을 짧게 준다. 엔진의 작업 큐나 상태 알림 처리기 안에서 기다리지 않는다.
    @discardableResult
    public func releaseVolumeRoot(_ path: String, timeout: TimeInterval = 2) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let trimmed = CanonicalPath.trimmed(path)
        let root = volumes.match(trimmed) ?? trimmed
        // 요청에서 빼고 다시 정리하게 한다(정리 중이던 앞 요청이 이 루트를 다시 넣지 않게 세대를 바꾼다).
        setVolumeRoots(volumes.requested(excluding: [root, trimmed]))
        let scan = volumes.cancelScan(for: root)
        let known = scan != nil || volumes.active.contains(root)
        // 그 사이 작업 큐가 이 루트의 훑기를 새로 시작했을 수 있으므로 거기서 지운 훑기도 기다린다.
        let late = OSAllocatedUnfairLock<VolumeRootScan?>(initialState: nil)
        let removed = DispatchSemaphore(value: 0)
        workQueue.async { [self] in
            if !isStopping, volumes.active.contains(root) {
                let cancelled = dropVolumeRoot(root)
                late.withLock { $0 = cancelled }
                syncVolumeState()
                restartStreamIfNeeded()
            }
            removed.signal()
        }
        guard known else { return true }
        let waited = removed.wait(timeout: .now() + max(0, deadline.timeIntervalSinceNow)) == .success
        var stopped = scan?.waitUntilStopped(deadline: deadline) ?? true
        if let other = late.withLock({ $0 }), other !== scan {
            stopped = other.waitUntilStopped(deadline: deadline) && stopped
        }
        return waited && stopped
    }

    // MARK: - 작업 큐에서

    /// 기본 루트와 볼륨 루트를 합친 감시 경로.
    var watchedPaths: [String] { roots + volumes.active }

    /// 바란 볼륨 루트와 지금 것을 맞춘다. 인덱스가 아직 없으면(시작 전, 첫 색인 중) 미룬다. 작업 큐에서 부른다.
    func applyVolumeRoots(restartingStream: Bool = true) {
        guard updater != nil, !isStopping, let desired = volumes.desired else { return }
        var wanted: [String] = []
        for path in desired where !wanted.contains(path) {
            // 기본 루트와 같거나 그것을 품은 경로는 같은 항목을 두 번 넣게 되므로 뺀다.
            if roots.contains(where: { CanonicalPath.isSameOrDescendant($0, of: path) }) { continue }
            wanted.append(path)
        }
        let current = volumes.active
        let removed = current.filter { !wanted.contains($0) }
        let added = wanted.filter { !current.contains($0) }
        guard !removed.isEmpty || !added.isEmpty else { return }
        for root in removed { dropVolumeRoot(root) }
        added.forEach(startVolumeScan)
        syncVolumeState()
        if restartingStream { restartStreamIfNeeded() }
    }

    /// 볼륨 루트를 인덱스에서 뺀다. 훑는 중이면 먼저 취소한다(취소가 먼저라야 빌더가 지운 ID 아래에 넣지 않는다).
    @discardableResult
    func dropVolumeRoot(_ root: String) -> VolumeRootScan? {
        let cancelled = volumes.cancelScan(for: root)
        volumes.deactivate(root)
        index.write { store in
            for id in store.roots where store.name(of: id) == root {
                store.removeSubtree(id)
            }
        }
        blocked.removeAll(under: root)
        updateStatus {
            $0.scanningVolumes[root] = nil
            $0.setBlocked(blocked.all)
        }
        return cancelled
    }

    /// 루트를 (다시) 훑는다. 지금 인덱스에 넣고, 작업 큐 밖의 스레드에서 돈다.
    func startVolumeScan(_ root: String) {
        let index = self.index
        let builder = IndexBuilder(
            index: index, exclusions: configuration.exclusions, crossesVolumes: configuration.crossesVolumes
        )
        builder.qualityOfService = configuration.indexingQualityOfService
        builder.blockedDirectories = blocked
        builder.lister = directoryLister
        // 늦게 열린 폴더는 막힌 목록만 고친다. 거부 수는 기본 색인의 것(전체 디스크 접근 안내, 스냅샷에 저장)과 섞지 않는다.
        builder.onLateDirectory = { [weak self] _ in
            guard let self else { return }
            self.workQueue.async { self.updateStatus { $0.setBlocked(self.blocked.all) } }
        }
        let scan = VolumeRootScan(path: root, builder: builder, startEventID: FileEventStream.currentEventID)
        volumes.register(scan)
        volumes.activate(root)
        updateStatus { $0.scanningVolumes[root] = IndexBuilder.Progress() }
        let quality = DispatchQoS(configuration.indexingQualityOfService).qosClass
        DispatchQueue.global(qos: quality).async { [weak self] in
            let report = Self.runVolumeScan(scan, in: index) { progress in
                self?.updateStatus { if $0.scanningVolumes[root] != nil { $0.scanningVolumes[root] = progress } }
            }
            scan.driverFinished()
            self?.workQueue.async { self?.volumeScanFinished(scan, report: report) }
        }
    }

    /// 루트를 만들고(이미 있으면 비우고) 그 아래를 색인한다. 루트가 없거나 폴더가 아니면 nil.
    private static func runVolumeScan(
        _ scan: VolumeRootScan,
        in index: FileIndex,
        onProgress: @escaping (IndexBuilder.Progress) -> Void
    ) -> IndexBuilder.Report? {
        let builder = scan.builder
        guard !builder.isCancelled else { return cancelledReport }
        guard let attributes = DirectoryScanner.attributes(of: scan.path), attributes.kind.contains(.directory) else {
            return nil
        }
        let id: IndexStore.ID? = index.write { store in
            // 잠금 안에서 본다: 취소한 쪽은 그 뒤에 이 잠금을 잡고 루트를 지우므로, 취소 뒤에 루트를 다시 만들지 않는다.
            guard !builder.isCancelled else { return nil }
            for existing in store.roots where store.name(of: existing) == scan.path {
                store.removeSubtree(existing)
            }
            return store.addRoot(path: scan.path, modified: attributes.modified)
        }
        guard let id else { return cancelledReport }
        return builder.indexContents(of: [(id, scan.path)], onProgress: onProgress)
    }

    private static var cancelledReport: IndexBuilder.Report {
        var report = IndexBuilder.Report()
        report.cancelled = true
        return report
    }

    private func volumeScanFinished(_ scan: VolumeRootScan, report: IndexBuilder.Report?) {
        guard volumes.unregister(scan), !isStopping else { return }
        guard let report else {
            // 훑기 전에 루트가 사라졌다(해제됐거나 지워짐).
            loseVolumeRoots([scan.path])
            return
        }
        guard !report.cancelled else { return }
        updateStatus {
            $0.scanningVolumes[scan.path] = nil
            $0.setBlocked(blocked.all)
        }
        if scan.deferredOverflowed {
            startVolumeScan(scan.path)
            syncVolumeState()
            return
        }
        // 훑는 동안 온 변경을 다시 맞춘다. 디스크의 지금 상태를 읽어 맞추므로 이미 반영된 것은 그대로다.
        let deferred = scan.deferredEvents.values.sorted { $0.id < $1.id }
        if !deferred.isEmpty, let updater {
            applyVolumeOutcome(updater.apply(deferred))
        }
    }

    /// 사라진 볼륨 루트를 빼고 요청에서도 지운다. 감시 경로가 바뀌므로 스트림을 다시 만든다.
    func loseVolumeRoots(_ lost: [String]) {
        let active = volumes.active
        let gone = lost.filter(active.contains)
        guard !gone.isEmpty else { return }
        for root in gone {
            dropVolumeRoot(root)
            volumes.forget(root)
        }
        syncVolumeState()
        // 스트림 콜백 안에서 그 스트림을 해제하지 않도록 다음 블록에서 다시 만든다.
        workQueue.async { [weak self] in self?.restartStreamIfNeeded() }
    }

    /// 갱신기가 알린 볼륨 루트의 변화(사라짐, 통째로 다시 훑기)를 처리한다.
    func applyVolumeOutcome(_ outcome: IndexUpdater.Outcome) {
        loseVolumeRoots(outcome.lostRoots)
        let active = volumes.active
        var restarted = false
        for root in outcome.rootsToRescan where active.contains(root) && !outcome.lostRoots.contains(root) {
            // 훑는 중이면 그 훑기가 디스크를 직접 읽는다. 훑기 시작 뒤의 유실은 `deferVolumeEvents`가 표시해 두었다.
            guard volumes.scan(for: root) == nil else { continue }
            startVolumeScan(root)
            restarted = true
        }
        if restarted { syncVolumeState() }
    }

    /// 훑는 중인 볼륨 루트 아래의 이벤트를 갱신기에 넘기지 않고 그 훑기에 미뤄 둔다(끝나면 다시 맞춘다).
    /// 훑기 시작 전의 이벤트는 훑기가 이미 반영하므로 버린다.
    func deferVolumeEvents(_ events: [FileEvent]) -> [FileEvent] {
        let scans = volumes.scans
        guard !scans.isEmpty else { return events }
        let allRoots = watchedPaths
        let passThrough: FileEventFlags = [.historyDone, .rootChanged, .mount, .unmount, .eventIdsWrapped]
        let rescanFlags: FileEventFlags = [.mustScanSubDirs, .userDropped, .kernelDropped]
        return events.filter { event in
            if !event.flags.isDisjoint(with: passThrough) { return true }
            let path = CanonicalPath.trimmed(event.path)
            var owner: String?
            for root in allRoots where CanonicalPath.isSameOrDescendant(path, of: root) {
                if owner == nil || root.utf8.count > owner!.utf8.count { owner = root }
            }
            guard let owner, let scan = scans.first(where: { $0.path == owner }) else {
                // 훑는 루트를 품은 위쪽 경로의 다시 훑기: 훑기 시작 뒤에 일어났으면 끝난 뒤 통째로 다시 훑는다.
                if !event.flags.isDisjoint(with: rescanFlags) {
                    for scan in scans where event.id > scan.startEventID
                        && CanonicalPath.isSameOrDescendant(scan.path, of: path) {
                        scan.deferredOverflowed = true
                    }
                }
                return true
            }
            if event.id > scan.startEventID { scan.deferEvent(event) }
            return false
        }
    }

    /// 감시 경로가 바뀌었으면 스트림을 새 경로로 다시 만든다. 갱신기가 마지막으로 반영한 이벤트부터 재생하므로
    /// 그 사이 이벤트를 잃지 않는다(이미 반영한 것이 다시 와도 디스크 상태로 맞추므로 괜찮다). 스트림 콜백 안에서 부르지 않는다.
    func restartStreamIfNeeded() {
        guard !isStopping, let updater else { return }
        let paths = watchedPaths
        if let stream, stream.paths == paths { return }
        stream?.stop()
        stream = nil
        let options = FileEventStream.Options(latency: configuration.eventLatency, sinceEventID: updater.lastEventID)
        let newStream = FileEventStream(paths: paths, options: options, queue: workQueue) { [weak self] events in
            self?.handle(events)
        }
        if newStream.start() { stream = newStream }
    }

    /// 갱신기와 상태에 지금 볼륨 루트를 알린다.
    func syncVolumeState() {
        let active = volumes.active
        updater?.detachableRoots = Set(active)
        updateStatus { status in
            status.volumeRoots = active
            status.scanningVolumes = status.scanningVolumes.filter { active.contains($0.key) }
        }
    }

    /// 기본 루트를 다시 색인하기 전에 볼륨 루트의 훑기를 멈추고 목록을 비운다. 새 인덱스가 준비되면
    /// `beginWatching`이 바란 목록대로 다시 훑는다(옛 인덱스에 넣던 훑기는 버려진다).
    func suspendVolumeRoots() {
        volumes.cancelAll()
        updater?.detachableRoots = []
        updateStatus {
            $0.volumeRoots = []
            $0.scanningVolumes = [:]
        }
    }
}

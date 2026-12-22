import Foundation

// MARK: - 열리지 않던 폴더

extension QuickSearchEngine {
    /// 열기를 기다리던 폴더의 읽기가 끝났다(허용됐거나 거부됐다). 상태를 고친다.
    func lateDirectoryFinished(_ late: IndexBuilder.LateDirectory) {
        workQueue.async { [self] in
            catchUpSkipped(under: late.path)
            updateStatus {
                $0.setBlocked(blocked.all)
                if late.denied {
                    $0.permissionDeniedCount += 1
                    if $0.deniedPaths.count < IndexBuilder.deniedPathLimit { $0.deniedPaths.append(late.path) }
                }
            }
        }
    }

    /// 갱신 중 멈췄던 경로가 열렸다. 그 폴더를 다시 읽는다.
    func rescanUnblocked(_ path: String) {
        guard let updater, !isStopping else { return }
        updater.skippedDirectories.remove(path)
        var outcome = IndexUpdater.Outcome()
        updater.rescan(path, outcome: &outcome)
        updateStatus { $0.setBlocked(blocked.all) }
    }

    /// 빌더가 `path`를 늦게 채우는 동안 그 아래에서 바뀐 것은 갱신기가 건너뛰었다. 그런 것이 있었으면 폴더를 다시 읽어 맞춘다.
    /// 작업 큐에서 부른다.
    func catchUpSkipped(under path: String) {
        guard updater?.skippedDirectories.contains(path) == true else { return }
        rescanUnblocked(path)
    }

    /// 스냅샷에서 시작했을 때, 그 색인 때 열리지 않던 폴더(동의 대기 등)를 백그라운드에서 다시 읽어 본다.
    /// 그 폴더를 읽던 스레드는 지난 프로세스와 함께 사라졌기 때문이다. 아직도 멈추면 다시 미뤄 두고
    /// 열리는 대로 채운다(색인과 같은 방식). 작업 큐는 쓰지 않는다(오래 걸릴 수 있다).
    func retryPendingDirectories(_ paths: [String], in index: FileIndex) {
        guard !paths.isEmpty, !isStopping else { return }
        let work: [(IndexStore.ID, String)] = paths.compactMap { path in
            index.lookup(path: path).map { ($0, path) }
        }
        guard !work.isEmpty else { return }
        let builder = IndexBuilder(
            index: index, exclusions: configuration.exclusions, crossesVolumes: configuration.crossesVolumes
        )
        builder.qualityOfService = configuration.indexingQualityOfService
        builder.blockedDirectories = blocked
        builder.lister = directoryLister
        builder.onLateDirectory = { [weak self] late in self?.lateDirectoryFinished(late) }
        setRetryBuilder(builder)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let report = builder.indexContents(of: work, onProgress: nil)
            guard let self, !report.cancelled else { return }
            self.setRetryBuilder(nil)
            self.workQueue.async { self.updateStatus { $0.setBlocked(self.blocked.all) } }
        }
    }
}

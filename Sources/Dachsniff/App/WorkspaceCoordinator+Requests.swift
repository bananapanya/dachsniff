import AppKit
import DachsniffCore

// MARK: - 다른 앱의 열기 요청, 서버, 꺼낸 볼륨

extension WorkspaceCoordinator {
    /// "폴더 열기"·"Finder에서 보기" 요청: 맨 앞 창의 활성 칸에 새 탭으로 연다(보기면 항목을 선택). 창이 없으면 새 창.
    func handle(_ request: OpenRequest) {
        let (folder, items): (URL, [URL])
        switch request {
        case .openFolder(let url): (folder, items) = (url, [])
        case .reveal(let parent, let selecting): (folder, items) = (parent, selecting)
        }
        guard let controller = frontmostController else {
            let controller = openNewWindow(at: folder)
            if !items.isEmpty { controller.activeBrowser?.select(afterLoading: items) }
            return
        }
        controller.openInNewTab(folder, selecting: items)
        bringToFront(controller)
    }

    /// 서버 볼륨이 마운트됐을 때(서버에 연결): 맨 앞 창의 활성 칸이 그 볼륨으로 간다. 창이 없으면 새 창.
    func showMountedVolume(_ url: URL) {
        guard let controller = frontmostController else {
            openNewWindow(at: url)
            return
        }
        controller.activeBrowser?.navigate(to: url)
        bringToFront(controller)
    }

    /// 볼륨이 해제되면(이 앱의 꺼내기든 다른 곳에서든) 그 볼륨을 보던 탭을 홈으로 보낸다.
    func volumeDidUnmount(_ volume: URL) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        for controller in controllers {
            controller.leaveVolume(volume, home: home)
        }
    }

    /// 볼륨이 붙으면 그 볼륨 안을 보던 탭을 다시 읽는다. 디스크보다 앱이 먼저 켜졌으면 복원한 탭이 읽지 못한 채 남아 있다.
    func volumeDidMount(_ volume: URL) {
        for controller in controllers { controller.reloadTabs(in: volume) }
    }

    func observeVolumes() {
        let events: [(Notification.Name, (WorkspaceCoordinator) -> (URL) -> Void)] = [
            (NSWorkspace.didMountNotification, WorkspaceCoordinator.volumeDidMount),
            (NSWorkspace.didUnmountNotification, WorkspaceCoordinator.volumeDidUnmount),
        ]
        volumeObservations = events.map { name, action in
            NotificationObservation(
                name: name, object: nil, center: NSWorkspace.shared.notificationCenter,
                receiving: { [weak self] note in
                    guard let self, let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
                    action(self)(volume)
                })
        }
    }
}

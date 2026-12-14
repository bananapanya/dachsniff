import AppKit
import DachsniffCore

// MARK: - 시스템 연동 명령 (정보 가져오기, iCloud, 꺼내기, 공유, 이동 메뉴, 서비스)
//
// 대상은 다른 명령과 같다(`activeView.actionItems`). 정보 가져오기는 대상이 없으면 지금 폴더(Finder와 같다).
// 다음으로 열기·공유·태그 하위 메뉴는 메뉴가 열릴 때 만든다(`FileContextMenu`, 파일 메뉴의 `FileMenuController`).

extension BrowserViewController {
    /// 대상 항목(선택되지 않은 항목을 우클릭했으면 그 항목, 아니면 선택 항목).
    var itemTargets: [URL] {
        activeView.actionItems.map(\.url)
    }

    /// 정보 가져오기 대상: 대상 항목, 없으면 지금 폴더.
    var infoTargets: [URL] {
        let urls = itemTargets
        return urls.isEmpty ? [currentURL] : urls
    }

    // MARK: - 정보 가져오기

    /// ⌘I. 항목마다 정보 창(너무 많으면 `InfoWindowPresenter`가 요약 창 하나로 바꾼다).
    @objc func getInfo(_ sender: Any?) {
        InfoWindowPresenter.shared.show(for: infoTargets)
    }

    /// ⌃⌘I. 여러 항목을 요약한 창 하나(Finder의 "요약 정보 가져오기").
    @objc func getSummaryInfo(_ sender: Any?) {
        InfoWindowPresenter.shared.showSummary(for: infoTargets)
    }

    // MARK: - iCloud

    /// 자리 표시자만 있는 iCloud 항목을 내려받기 시작한다.
    @objc func downloadCloudItems(_ sender: Any?) {
        performCloud(itemTargets) { try CloudSyncReader().requestDownload(of: $0) }
    }

    /// 이 Mac에서 내려받은 내용을 지운다(iCloud에는 남는다).
    @objc func evictCloudItems(_ sender: Any?) {
        performCloud(itemTargets) { try CloudSyncReader().evict($0) }
    }

    /// 백그라운드에서 항목마다 요청하고, 실패는 한국어 메시지로 알린다. 끝나면 장식을 다시 읽는다.
    private func performCloud(_ urls: [URL], _ request: @escaping (URL) throws -> Void) {
        let states = interactions.decorations.cloudStates(for: urls)
        let applicable = zip(urls, states).filter { $0.1.state != .notInCloud }.map(\.0)
        guard !applicable.isEmpty else { return }
        let window = view.window
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var errors: [Error] = []
            for url in applicable {
                do { try request(url) } catch { errors.append(error) }
            }
            DispatchQueue.main.async {
                ErrorPresenter.present(errors, in: window)
                self?.interactions.decorations.invalidate(applicable)
            }
        }
    }

    // MARK: - 꺼내기

    /// ⌘E. 대상 항목 가운데 볼륨 루트, 없으면 지금 폴더의 볼륨(`VolumeEjectTarget`).
    @objc func ejectVolumes(_ sender: Any?) {
        let volumes = ejectTargets(forContextMenu: false)
        guard !volumes.isEmpty else { return NSSound.beep() }
        VolumeEjectCommand.eject(volumes, window: view.window)
    }

    /// 꺼낼 볼륨. 문맥 메뉴는 고른 볼륨 루트만(빈 곳을 눌렀으면 없음), 파일 메뉴는 지금 폴더의 볼륨까지.
    func ejectTargets(forContextMenu: Bool) -> [VolumeInfo] {
        guard let volumes = volumeProvider?(), volumes.contains(where: \.canEject) else { return [] }
        let items = itemTargets
        if forContextMenu, items.isEmpty { return [] }
        return VolumeEjectTarget.volumes(actionItems: items, currentFolder: currentURL, ejectable: volumes)
    }

    // MARK: - 공유

    /// 위쪽 줄의 공유 단추. 마우스를 누른 동안(액션 안)에 선택기를 띄워야 한다(시스템 제약).
    @objc func shareFromToolbar(_ sender: Any?) {
        guard let button = sender as? NSView else { return }
        ShareMenu.showPicker(for: activeView.selectedItems.map(\.url), relativeTo: button)
    }

    // MARK: - 이동 메뉴

    /// 이동 메뉴의 고정 목적지. 메뉴 항목의 `tag`가 `GoDestination.menuTag`다.
    @objc func goToDestination(_ sender: Any?) {
        guard let tag = (sender as? NSMenuItem)?.tag, let destination = GoDestination(menuTag: tag) else { return }
        navigate(to: destination.url(home: FileManager.default.homeDirectoryForCurrentUser))
    }

    // MARK: - 서비스 메뉴

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        servicesProvider.validRequestor(forSendType: sendType, returnType: returnType)
            ?? super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    // MARK: - 메뉴 검사

    /// 이 파일의 명령이면 켤지 여부, 아니면 nil.
    func validateSystemCommand(_ menuItem: NSMenuItem) -> Bool? {
        switch menuItem.action {
        case #selector(getInfo(_:)), #selector(getSummaryInfo(_:)):
            return !isEditingText
        case #selector(downloadCloudItems(_:)):
            return interactions.decorations.cloudStates(for: itemTargets).contains(where: \.canDownload)
        case #selector(evictCloudItems(_:)):
            return interactions.decorations.cloudStates(for: itemTargets).contains(where: \.canEvict)
        case #selector(ejectVolumes(_:)):
            let isContext = menuItem.menu === activeView.contextMenu
            let volumes = ejectTargets(forContextMenu: isContext)
            menuItem.title = VolumeEjectTarget.menuTitle(for: volumes)
            return !volumes.isEmpty
        case #selector(goToDestination(_:)):
            guard let destination = GoDestination(menuTag: menuItem.tag) else { return false }
            return destination.isAvailable(home: FileManager.default.homeDirectoryForCurrentUser,
                                           directoryExists: FolderDisplayCache.shared.existsForMenu)
        default:
            return nil
        }
    }
}

// MARK: - 열기 요청

extension BrowserViewController {
    /// 폴더를 읽은 뒤 이 항목들을 선택한다(이미 읽었으면 바로). 열기 요청의 "Finder에서 보기"가 쓴다.
    func select(afterLoading urls: [URL]) {
        pendingSelection = (urls.map(\.standardizedFileURL), false)
        applyPendingSelection()
    }
}

import AppKit
import FinderPlusCore

/// 사용자가 고른 "꺼내기"(사이드바 단추·문맥 메뉴·⌘E)를 한다. 실패하면 `VolumeEjectError`의 한국어 설명을 시트로 알린다.
///
/// 꺼내기 전에 퀵서치 색인이 그 볼륨을 놓게 한다(`SearchIndexService.releaseVolume`). 색인 작업이 볼륨의 폴더를 열고 있으면
/// "사용 중"으로 꺼내기가 실패하기 때문이다. 기다리는 것은 백그라운드에서 하고(최대 `releaseTimeout`초) 꺼내기는 메인에서 시작한다.
/// 꺼내기가 실패하면 그 볼륨을 다시 색인한다.
///
/// 꺼낸 볼륨을 보던 칸이 홈으로 가는 것은 앱 전체가 `NSWorkspace.didUnmountNotification`으로 한다
/// (`WorkspaceCoordinator.volumeDidUnmount`). 다른 앱이나 Finder에서 꺼내도 같다(그때 색인은 `SearchVolumeSync`의
/// DiskArbitration 해제 승인으로 놓는다).
enum VolumeEjectCommand {
    /// 확인용(스냅샷). 설정하면 실제로 꺼내지 않고(색인도 놓지 않고) 이 클로저를 부른다.
    static var interceptor: ((VolumeInfo) -> Void)?
    /// 꺼내기 전에 볼륨을 놓게 할 퀵서치 색인. 앱이 넣는다.
    static weak var searchIndex: SearchIndexService?
    /// 색인이 볼륨을 놓기를 기다리는 최대 시간. 넘겨도 꺼내기는 해 본다.
    static let releaseTimeout: TimeInterval = 2

    static func eject(_ volumes: [VolumeInfo], window: NSWindow?, ejector: VolumeEjector = VolumeEjector()) {
        for volume in volumes {
            if let interceptor {
                interceptor(volume)
                continue
            }
            guard let index = searchIndex else {
                eject(volume, window: window, ejector: ejector, index: nil)
                continue
            }
            index.releaseVolume(volume.url, timeout: releaseTimeout) { _ in
                eject(volume, window: window, ejector: ejector, index: index)
            }
        }
    }

    private static func eject(_ volume: VolumeInfo, window: NSWindow?, ejector: VolumeEjector, index: SearchIndexService?) {
        ejector.eject(volume.url) { result in
            guard case .failure(let error) = result else { return }
            index?.cancelVolumeRelease(volume.url)
            present(error, in: window)
        }
    }

    static func present(_ error: VolumeEjectError, in window: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = error.message
        alert.addButton(withTitle: "확인")
        if let window, window.isVisible, window.attachedSheet == nil {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}

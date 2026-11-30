import AppKit
import FinderPlusCore

/// 사용자가 고른 "꺼내기"(사이드바 단추·문맥 메뉴·⌘E)를 한다. 실패하면 `VolumeEjectError`의 한국어 설명을 시트로 알린다.
///
/// 꺼낸 볼륨을 보던 칸이 홈으로 가는 것은 앱 전체가 `NSWorkspace.didUnmountNotification`으로 한다
/// (`WorkspaceCoordinator.volumeDidUnmount`). 다른 앱이나 Finder에서 꺼내도 같다.
enum VolumeEjectCommand {
    /// 확인용(스냅샷). 설정하면 실제로 꺼내지 않고 이 클로저를 부른다.
    static var interceptor: ((VolumeInfo) -> Void)?

    static func eject(_ volumes: [VolumeInfo], window: NSWindow?, ejector: VolumeEjector = VolumeEjector()) {
        for volume in volumes {
            if let interceptor {
                interceptor(volume)
                continue
            }
            ejector.eject(volume.url) { result in
                guard case .failure(let error) = result else { return }
                present(error, in: window)
            }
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

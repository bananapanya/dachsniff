import AppKit
import FinderPlusCore

/// 파일 끌어 놓기에서 목록·탭·사이드바가 같이 쓰는 부분: 끌어온 파일 읽기, 판정, 커서 표시.
/// 판정 규칙은 Core의 `FileDropPlanner`에 있다.
@MainActor
enum FileDragSupport {
    /// 끌어오는 쪽에 허락할 동작. 다른 앱(Finder)이 이동·복사·가상본을 고를 수 있고,
    /// Dock의 휴지통에 놓으면 `.delete`로 끝난다(그때는 끌기를 시작한 쪽이 휴지통으로 보낸다).
    nonisolated static let sourceOperations: NSDragOperation = [.copy, .move, .link, .generic, .delete]

    /// 끌어온 것 중 파일 URL. 파일이 아니면 빈 배열.
    static func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        let objects = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        return (objects as? [URL]) ?? []
    }

    /// `folder`에 놓으면 무엇을 할지. 지금 누르고 있는 ⌥·⌘와 끌어온 쪽이 허락한 동작을 본다.
    static func decision(_ info: NSDraggingInfo, into folder: URL) -> FileDropDecision {
        let urls = fileURLs(info)
        let modifiers = NSEvent.modifierFlags
        let mask = info.draggingSourceOperationMask
        return FileDropPlanner.decide(
            sources: urls,
            into: folder,
            optionKey: modifiers.contains(.option),
            commandKey: modifiers.contains(.command),
            sourceAllowsMove: !mask.isDisjoint(with: [.move, .generic])
        )
    }

    /// 커서 표시. 복사는 "+" 표시가 붙고 이동은 붙지 않는다. 끌어온 쪽이 허락한 동작 안에서 고른다.
    static func operation(for intent: TransferIntent, mask: NSDragOperation) -> NSDragOperation {
        switch intent {
        case .copy: return mask.contains(.copy) ? .copy : .generic
        case .move: return mask.contains(.move) ? .move : .generic
        }
    }
}

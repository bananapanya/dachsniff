import AppKit
import DachsniffCore

/// 파일 끌어 놓기에서 목록·탭·사이드바가 같이 쓰는 부분: 끌어온 파일 읽기, 판정, 커서 표시.
/// 판정 규칙은 Core의 `FileDropPlanner`에 있다.
enum FileDragSupport {
    /// 끌기 한 번. 마우스가 움직일 때마다 파일 수천 개를 다시 읽고 판정하지 않게 결과를 붙들어 둔다.
    private struct Session: Equatable {
        let sequence: Int
        let pasteboard: NSPasteboard.Name
        let changeCount: Int
    }
    private struct Question: Hashable {
        let folder: URL
        let optionKey, commandKey, allowsMove: Bool
    }
    private static var session: Session?
    private static var urls: [URL]?
    private static var decisions: [Question: FileDropDecision] = [:]
    /// 이번 끌기에서 답하는지 물어본 외장·네트워크 폴더.
    private static var asked: Set<String> = []
    private static let probes = BackgroundValueCache<String, Bool>(countLimit: 32) { FileManager.default.fileExists(atPath: $0) }

    private static func follow(_ info: NSDraggingInfo) {
        let current = Session(sequence: info.draggingSequenceNumber, pasteboard: info.draggingPasteboard.name,
                              changeCount: info.draggingPasteboard.changeCount)
        guard session != current else { return }
        session = current
        urls = nil
        decisions = [:]
        asked = []
    }

    /// 판정은 메인 스레드에서 폴더를 읽는다. 끊긴 서버나 잠든 디스크 위를 지나가기만 해도 앱이 1분 가까이 멈추지 않게,
    /// 내장 디스크가 아니면 답하는지부터 백그라운드에서 잠깐만 기다려 본다. 늦게라도 답하면 그다음 움직임부터 판정한다.
    private static func answers(_ folder: URL) -> Bool {
        let mounts = MountTable.current()
        guard mounts.isExternal(folder) || !mounts.canCheck(folder) else { return true }
        let path = folder.path
        if asked.insert(path).inserted {
            probes.refresh(path)
            return probes.wait(for: [path], timeout: 0.1)
        }
        return !probes.isPending(path)
    }

    /// 끌어오는 쪽에 허락할 동작. 다른 앱(Finder)이 이동·복사·가상본을 고를 수 있고,
    /// Dock의 휴지통에 놓으면 `.delete`로 끝난다(그때는 끌기를 시작한 쪽이 휴지통으로 보낸다).
    nonisolated static let sourceOperations: NSDragOperation = [.copy, .move, .link, .generic, .delete]

    /// 끌어온 것 중 파일 URL. 파일이 아니면 빈 배열.
    static func fileURLs(_ info: NSDraggingInfo) -> [URL] {
        follow(info)
        if let urls { return urls }
        let objects = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        let read = (objects as? [URL]) ?? []
        urls = read
        return read
    }

    /// `folder`에 놓으면 무엇을 할지. 지금 누르고 있는 ⌥·⌘와 끌어온 쪽이 허락한 동작을 본다.
    /// `isDropping`이면 끄는 동안의 판정을 믿지 않고 디스크를 다시 본다.
    static func decision(_ info: NSDraggingInfo, into folder: URL, isDropping: Bool = false) -> FileDropDecision {
        let sources = fileURLs(info)
        let modifiers = NSEvent.modifierFlags
        let question = Question(
            folder: folder, optionKey: modifiers.contains(.option), commandKey: modifiers.contains(.command),
            allowsMove: !info.draggingSourceOperationMask.isDisjoint(with: [.move, .generic]))
        if !isDropping {
            if let known = decisions[question] { return known }
            guard answers(folder) else { return .refuse }
        }
        let decision = FileDropPlanner.decide(
            sources: sources, into: folder, optionKey: question.optionKey, commandKey: question.commandKey,
            sourceAllowsMove: question.allowsMove)
        decisions[question] = decision
        return decision
    }

    /// 커서 표시. 복사는 "+" 표시가 붙고 이동은 붙지 않는다. 끌어온 쪽이 허락한 동작 안에서 고른다.
    static func operation(for intent: TransferIntent, mask: NSDragOperation) -> NSDragOperation {
        switch intent {
        case .copy: return mask.contains(.copy) ? .copy : .generic
        case .move: return mask.contains(.move) ? .move : .generic
        }
    }
}

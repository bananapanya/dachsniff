import Foundation

/// 붙여넣기·드롭이 복사인지 이동인지. ⌘C 뒤의 ⌘V는 복사, ⌘X 뒤의 ⌘V(또는 ⌥⌘V)는 이동이다.
public enum TransferIntent: Equatable {
    case copy
    case move

    /// Finder의 드래그 규칙: 같은 볼륨이면 이동, 다른 볼륨이면 복사.
    /// ⌥는 복사로, ⌘는 이동으로 강제한다(둘 다면 ⌥가 이긴다. Finder는 ⌥⌘를 가상본 만들기로 쓴다).
    public static func forDrop(
        sources: [URL],
        into folder: URL,
        optionKey: Bool = false,
        commandKey: Bool = false
    ) -> TransferIntent {
        if optionKey { return .copy }
        if commandKey { return .move }
        let allSameVolume = sources.allSatisfy { FileSystemPrimitives.sameVolume($0, folder) }
        return allSameVolume ? .move : .copy
    }
}

/// 잘라내기·복사로 클립보드에 올린 항목. UI는 이것을 `NSPasteboard`와 함께 들고 있다가 붙여넣는다.
public struct PendingTransfer: Equatable {
    public let urls: [URL]
    public let intent: TransferIntent

    public init(urls: [URL], intent: TransferIntent) {
        self.urls = urls
        self.intent = intent
    }

    /// `folder`에 붙여넣는 작업. 이동을 붙여넣은 뒤에는 Finder처럼 대기 중인 잘라내기를 비운다
    /// (`clearsAfterPaste`).
    public func pasteOperation(into folder: URL) -> FileOperation {
        FileOperation.transfer(urls, into: folder, intent: intent)
    }

    /// 이동이 성공한 항목은 잘라내기 표시에서 뺀다. 복사는 여러 번 붙여넣을 수 있다.
    public var clearsAfterPaste: Bool { intent == .move }

    /// 이미 사라진 항목을 뺀다. 모두 사라졌으면 nil(붙여넣기 메뉴를 끈다).
    public func existingOnly() -> PendingTransfer? {
        let alive = urls.filter { FileSystemPrimitives.exists($0) }
        return alive.isEmpty ? nil : PendingTransfer(urls: alive, intent: intent)
    }
}

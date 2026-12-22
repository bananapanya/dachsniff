import Foundation

/// ⌘X로 클립보드에 올린 항목의 표시. 클립보드에는 Finder와 같은 파일 URL만 올라가고,
/// "잘라냈다"는 사실은 이 앱만 안다.
///
/// 표시는 그때의 클립보드 변경 번호(`NSPasteboard.changeCount`)에 묶인다. 그 뒤 누군가
/// (이 앱의 복사하기, 다른 앱) 클립보드를 바꾸면 번호가 달라져 표시는 무효가 된다.
public struct CutMarker: Equatable {
    /// 잘라낸 항목의 표준화한 경로.
    public private(set) var paths: Set<String>
    public private(set) var isPasting = false
    public let changeCount: Int

    public init(urls: [URL], changeCount: Int) {
        paths = Set(urls.map(Self.key))
        self.changeCount = changeCount
    }

    /// 클립보드가 표시한 뒤로 그대로인지.
    public func isCurrent(changeCount current: Int) -> Bool {
        current == changeCount
    }

    /// 목록에서 흐리게 그릴 항목인지.
    public func contains(_ url: URL) -> Bool {
        paths.contains(Self.key(url))
    }

    /// 한 번에 한 이동만 허용한다. 이동 중에는 흐리게 표시하되 다시 붙여넣지 않는다.
    public mutating func beginPaste() -> Bool {
        guard !isPasting else { return false }
        isPasting = true
        return true
    }

    /// 취소·충돌 건너뛰기·부분 실패에서는 옮겨진 원본만 뺀다. 다른 앱의 새 클립보드는 건드리지 않는다.
    public func finishing(_ result: FileOperationResult, changeCount current: Int) -> CutMarker? {
        guard isCurrent(changeCount: current) else { return nil }
        var next = self
        next.isPasting = false
        next.paths.subtract(result.completedMoveSources.map(Self.key))
        return next.paths.isEmpty ? nil : next
    }

    static func key(_ url: URL) -> String { ItemListDiff.key(for: url) }
}

/// 붙여넣기(⌘V)·여기로 이동(⌥⌘V)이 무엇을 할지 정한다.
public enum PastePlanner {
    /// 클립보드의 파일로 할 일. 파일이 없거나 모두 사라졌으면 nil(붙여넣기 메뉴를 끈다).
    ///
    /// - 이 앱이 잘라낸 항목이 그대로 클립보드에 있으면 이동, 아니면 복사(Finder·다른 앱에서 복사한 파일 포함).
    /// - `forceMove`(⌥⌘V)면 어디서 왔든 이동한다(Finder의 "항목을 여기로 이동").
    public static func pendingTransfer(
        fileURLs: [URL],
        cut: CutMarker?,
        changeCount: Int,
        forceMove: Bool
    ) -> PendingTransfer? {
        guard !fileURLs.isEmpty else { return nil }
        if let cut, cut.isCurrent(changeCount: changeCount) {
            guard !cut.isPasting else { return nil }
            return PendingTransfer(urls: fileURLs.filter(cut.contains), intent: .move).existingOnly()
        }
        return PendingTransfer(urls: fileURLs, intent: forceMove ? .move : .copy).existingOnly()
    }

    /// `pendingTransfer`가 있을지만 본다. 메뉴를 열 때마다 불리므로 남아 있는 항목을 하나 찾으면 끝낸다.
    public static func canTransfer(fileURLs: [URL], cut: CutMarker?, changeCount: Int) -> Bool {
        guard let cut, cut.isCurrent(changeCount: changeCount) else {
            return fileURLs.contains(where: FileSystemPrimitives.exists)
        }
        return !cut.isPasting && fileURLs.contains { cut.contains($0) && FileSystemPrimitives.exists($0) }
    }
}

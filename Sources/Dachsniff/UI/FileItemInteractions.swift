import AppKit
import DachsniffCore

/// 놓을 곳 판정 결과: 넣을 폴더, 복사·이동, 항목(폴더) 위인지 빈 곳인지, 커서 표시.
struct FileDropTarget {
    let folder: URL
    let intent: TransferIntent
    /// 폴더 항목 위에 놓는다(그 항목을 강조). false면 빈 곳(화면 전체를 강조).
    let isItem: Bool
    let operation: NSDragOperation
}

/// 모든 보기 방식(목록·아이콘·컬럼·갤러리)이 같이 쓰는 파일 조작 연결. 칸(탭) 하나에 하나이고,
/// 보기 방식을 바꿔도 그대로 새 화면에 넘긴다.
///
/// - 끌기: 항목을 파일 URL로 내보내고, 끝났을 때 휴지통(Dock)·다른 앱의 이동을 칸에 알린다.
/// - 놓기: 폴더 항목 위면 그 폴더, 빈 곳이면 `folderURL`(지금 폴더. 검색 결과면 nil이라 받지 않는다).
///   폴더 항목이 받지 않으면(폴더를 그 자신 위에) 빈 곳으로 다시 본다. 이동·복사는 `FileDropPlanner` 규칙이다.
/// - 그 자리 이름 변경: `renameController` 하나를 화면들이 쓴다. 화면은 이름 칸(입력란)만 내준다.
/// - 잘라내기(⌘X) 표시: 화면은 `isCut`으로 흐리게 그릴 항목을 묻는다.
/// - 장식(태그 점, iCloud 상태): 화면은 칸을 채울 때 `decorations`에 묻는다(보이는 항목만 백그라운드에서 읽는다).
/// 실제 파일 작업은 콜백을 받은 칸(BrowserViewController)이 한다.
final class FileItemInteractions: NSObject {
    /// 그 자리 이름 변경을 확정했을 때. 이름은 이미 검사와 확인을 마쳤다.
    var onRename: ((FileItem, String) -> Void)?
    /// 파일을 놓았을 때: 놓은 파일, 넣을 폴더, 복사·이동.
    var onDropFiles: (([URL], URL, TransferIntent) -> Void)?
    /// 끌어 간 항목을 Dock의 휴지통에 놓았을 때(끌기를 시작한 쪽이 휴지통으로 보내야 한다).
    var onDragToTrash: (([URL]) -> Void)?
    /// 끌어 간 항목을 다른 앱(Finder 등)이 옮겼을 때.
    var onDragMovedOutside: (() -> Void)?
    /// 잘라낸(⌘X) 항목인지.
    var isCut: ((URL) -> Bool)?
    /// 빈 곳에 놓은 파일이 들어갈 폴더. nil이면 빈 곳에 놓기를 받지 않는다(검색 결과).
    var folderURL: URL?

    let renameController = FileRenameController()
    let decorations = ItemDecorationController()

    override init() {
        super.init()
        renameController.onCommit = { [weak self] item, name in
            self?.onRename?(item, name)
        }
    }

    var isRenaming: Bool { renameController.isActive }

    func isCut(_ url: URL) -> Bool {
        isCut?(url) ?? false
    }

    /// 화면이 이름 편집을 시작할 때 부른다. `field`는 그 항목의 이름 칸, `provider`는 검사에 걸려 다시 편집할 때
    /// 칸을 다시 찾는 방법, `onEnd`는 편집이 끝난 뒤 화면이 할 일(미룬 갱신, 포커스).
    @discardableResult
    func beginRenaming(_ item: FileItem, in field: NSTextField,
                       provider: @escaping (FileItem) -> NSTextField?, onEnd: @escaping () -> Void) -> Bool {
        guard !isRenaming, field.window != nil else { return false }
        renameController.fieldProvider = provider
        renameController.onEnd = onEnd
        renameController.begin(item, in: field)
        return true
    }

    // MARK: - 끌기

    /// 끌기를 시작할 항목의 대지 쓰기 객체. 이름을 고치는 동안은 끌지 않는다.
    func pasteboardWriter(for item: FileItem) -> NSPasteboardWriting? {
        isRenaming ? nil : item.url as NSURL
    }

    /// 끌기가 시작됐을 때. 뒤에 있는 창에서 끌었으면 놓은 뒤에도 그 창을 앞으로 올리지 않는다
    /// (누를 때 창 순서를 미룬 쪽: 표, 아이콘 칸). Finder처럼 놓을 곳의 창이 가려지지 않는다.
    func draggingBegan() {
        NSApp.preventWindowOrdering()
    }

    /// 끌기가 끝났을 때. 앱 안에 놓은 경우는 놓은 쪽이 작업을 큐에 넣었고, 끝나면 목록이 다시 읽힌다.
    func draggingEnded(_ session: NSDraggingSession, operation: NSDragOperation) {
        if operation.contains(.delete) {
            let urls = session.draggingPasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
            ) as? [URL] ?? []
            if !urls.isEmpty { onDragToTrash?(urls) }
        } else if operation.contains(.move) || operation.contains(.generic) {
            onDragMovedOutside?()
        }
    }

    // MARK: - 놓기

    /// 놓을 곳. `item`은 끌기 위치 아래의 항목(없으면 빈 곳), `background`는 빈 곳의 폴더다
    /// (목록·아이콘·갤러리는 `folderURL`, 컬럼은 그 컬럼의 폴더). 받을 수 없으면 nil.
    func dropTarget(_ info: NSDraggingInfo, item: FileItem?, background: URL?, isDropping: Bool = false) -> FileDropTarget? {
        guard !isRenaming else { return nil }
        if let item, item.isBrowsable, let intent = FileDragSupport.decision(info, into: item.url, isDropping: isDropping).intent {
            return target(item.url, intent: intent, isItem: true, info: info)
        }
        guard let background, let intent = FileDragSupport.decision(info, into: background, isDropping: isDropping).intent else { return nil }
        return target(background, intent: intent, isItem: false, info: info)
    }

    /// 놓기를 받는다. 다시 판정해 받을 수 있을 때만 작업을 넘긴다.
    func acceptDrop(_ info: NSDraggingInfo, item: FileItem?, background: URL?) -> Bool {
        guard let target = dropTarget(info, item: item, background: background, isDropping: true) else { return false }
        onDropFiles?(FileDragSupport.fileURLs(info), target.folder, target.intent)
        return true
    }

    private func target(_ folder: URL, intent: TransferIntent, isItem: Bool, info: NSDraggingInfo) -> FileDropTarget {
        FileDropTarget(folder: folder, intent: intent, isItem: isItem,
                       operation: FileDragSupport.operation(for: intent, mask: info.draggingSourceOperationMask))
    }
}

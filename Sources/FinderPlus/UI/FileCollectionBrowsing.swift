import AppKit
import FinderPlusCore

/// 보기 설정(정렬·그룹·아이콘 크기·글자 크기)을 받는 화면. 네 보기 방식(목록·아이콘·컬럼·갤러리)이 모두 따른다.
///
/// `FileBrowsingView`에는 설정 개념이 없어 따로 둔다. BrowserViewController는 보기 방식과 무관하게 `apply`만 부른다.
protocol ViewSettingsApplying: FileBrowsingView {
    /// 지금 적용된 설정.
    var viewSettings: ViewSettings { get }
    /// 설정을 적용한다. 정렬·그룹이 바뀌면 선택을 유지한 채 다시 배치한다. `onViewSettingsChange`는 부르지 않는다.
    func apply(_ settings: ViewSettings)
    /// 사용자가 화면 안에서 설정을 바꿨을 때(확대/축소 제스처로 아이콘 크기 등). 제스처가 끝날 때 한 번 부른다.
    var onViewSettingsChange: ((ViewSettings) -> Void)? { get set }
}

/// 컬렉션 뷰로 그리는 화면(아이콘, 갤러리)에 드래그 앤 드롭·이름 바꾸기·잘라내기 표시를 붙이기 위한 접근점.
/// 좌표는 모두 `collectionView` 좌표다.
protocol FileCollectionBrowsing: FileBrowsingView {
    /// 끌기 유형 등록(`registerForDraggedTypes`), 끌기 마스크 설정, 이름 편집 필드를 얹는 데 쓴다.
    var collectionView: FileCollectionView { get }
    /// 끌어 놓기 관련 `NSCollectionViewDelegate` 메서드를 넘겨받는 대상
    /// (pasteboardWriterForItemAt, canDragItemsAt, draggingSession willBegin/endedAt,
    /// updateDraggingItemsForDrag, validateDrop, acceptDrop). 화면이 뜰 때 따로 정해 두지 않았으면
    /// 칸의 `interactions`로 잇는 기본 처리기(`CollectionDragDropHandler`)가 들어간다.
    var dragDropDelegate: NSCollectionViewDelegate? { get set }
    /// 잘라낸(⌘X) 항목. 흐리게 그린다.
    var cutURLs: Set<URL> { get set }
    /// ⌘-더블클릭. 없으면 `onOpen`으로 연다.
    var onOpenInNewTab: (([FileItem]) -> Void)? { get set }

    func item(at indexPath: IndexPath) -> FileItem?
    func indexPath(for url: URL) -> IndexPath?
    func item(at point: NSPoint) -> FileItem?
    /// 항목 이름이 그려진 영역(선택 배경 포함). 화면 밖이어도 계산한다. 이름을 그리지 않는 화면(갤러리)은 nil.
    func labelFrame(for url: URL) -> NSRect?
    /// 항목 칸 전체의 영역(끌기 이미지·놓기 강조에 쓴다).
    func itemFrame(for url: URL) -> NSRect?
}

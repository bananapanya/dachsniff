import AppKit
import DachsniffCore

/// 한 폴더의 항목을 보여 주는 화면(목록, 아이콘, 컬럼, 갤러리)의 공통 계약.
/// BrowserViewController는 보기 방식과 무관하게 이 계약으로만 화면을 다룬다.
protocol FileBrowsingView: NSViewController {
    /// 항목을 열 때(더블클릭, Return).
    var onOpen: (([FileItem]) -> Void)? { get set }
    /// 뒤로 가기 키(Delete)를 눌렀을 때.
    var onBack: (() -> Void)? { get set }
    var onSelectionChange: (() -> Void)? { get set }
    var contextMenu: NSMenu? { get set }

    var itemCount: Int { get }
    var selectedItems: [FileItem] { get }
    /// 액션 대상. 선택되지 않은 항목을 우클릭했으면 그 항목, 아니면 선택 항목.
    var actionItems: [FileItem] { get }
    /// 메뉴 검사에서 개수만 필요할 때 전체 선택을 정렬하거나 파일 배열로 만들지 않는다.
    var actionItemCount: Int { get }

    /// 폴더의 항목을 표시한다. 정렬은 화면이 맡는다.
    func show(_ items: [FileItem])
    func select(_ url: URL)
    /// 키 입력을 받도록 포커스를 가져온다.
    func focus()
    /// Quick Look 패널을 여닫는다.
    func togglePreview()
}

import AppKit
import DachsniffCore

/// 칸(BrowserViewController)이 모든 보기 방식(목록·아이콘·컬럼·갤러리)에 요구하는 나머지.
/// `FileBrowsingView`(열기·선택·포커스·Quick Look)와 `ViewSettingsApplying`(정렬·그룹·크기)에 더해
/// 새 탭에서 열기, Esc, 여러 항목 선택, 상태를 지키는 갱신(실시간 갱신), 파일 작업 연결을 맡는다.
protocol PaneContentView: ViewSettingsApplying {
    /// ⌘-더블클릭. 없으면 `onOpen`으로 연다.
    var onOpenInNewTab: (([FileItem]) -> Void)? { get set }
    /// Esc. 처리했으면 true(검색 닫기). 없거나 false면 기본 동작.
    var onCancel: (() -> Bool)? { get set }
    /// 칸 하나에 하나인 파일 조작 연결(끌기·놓기·이름 변경·잘라내기 표시). 화면을 만들 때 받는다.
    var interactions: FileItemInteractions { get }
    /// 보여 주는 항목, 표시 순서대로(컬럼 보기는 가장 깊은 폴더 컬럼).
    var items: [FileItem] { get }
    /// 항목마다 있는 폴더를 도움말로 보여 줄지(검색 결과처럼 여러 폴더의 항목이 섞일 때).
    var showsItemLocations: Bool { get set }

    /// 항목을 바꾼다. `keepingState`면 같은 폴더를 다시 읽은 것으로 보고 선택·스크롤 위치를 지키고,
    /// 바뀐 것이 없으면 다시 그리지 않는다. 이름을 고치는 중이면 끝난 뒤 반영한다.
    func show(_ items: [FileItem], keepingState: Bool)
    /// 보이는 항목만 선택하고 첫 항목이 보이게 한다. 하나라도 선택했으면 true.
    @discardableResult func select(_ urls: [URL]) -> Bool
    var positionScrollView: NSScrollView? { get }
    var selectionForHistory: [URL] { get }
    func invertSelection()
    func clearSelection()
    /// 그 자리 이름 변경을 시작한다. 화면에 없으면 false.
    @discardableResult func beginRenaming(_ url: URL) -> Bool
    /// 잘라내기 표시가 바뀌었을 때 다시 그린다(선택은 그대로).
    func refreshCutState()
    /// 장식(태그 점, iCloud 상태)이 바뀐 항목(`ItemListDiff.key`)의 보이는 칸만 다시 채운다. 다시 읽거나 배치하지 않는다.
    func refreshDecorations(_ keys: Set<String>)
}

extension PaneContentView {
    func show(_ items: [FileItem]) {
        show(items, keepingState: false)
    }

    func select(_ url: URL) {
        select([url])
    }
}

extension NSTableView {
    /// 편집기와 선택을 그대로 두고, 이미 만들어진 칸만 행마다 한 번 판정해 흐리게 한다.
    func updateFileDimming(_ isDimmed: (Int) -> Bool?) {
        enumerateAvailableRowViews { view, row in
            guard let dimmed = isDimmed(row) else { return }
            let alpha: CGFloat = dimmed ? 0.5 : 1
            for column in 0..<view.numberOfColumns {
                guard let cell = view.view(atColumn: column) as? NSView, cell.alphaValue != alpha else { continue }
                cell.alphaValue = alpha
            }
        }
    }
}

/// 컬럼 보기만의 탐색 계약(자세한 규칙은 `ColumnViewController`). 컬럼은 스스로 폴더를 읽는다.
protocol ColumnNavigatingView: PaneContentView {
    /// 사용자가 선택으로 가장 깊은 폴더를 바꿨을 때.
    var onColumnPathChange: ((URL) -> Void)? { get set }
    var onBeforeColumnChange: (() -> Void)? { get set }
    /// 컬럼 하나를 읽었을 때(그 컬럼의 폴더). 칸이 기다리던 선택·상태 줄을 맞추는 데 쓴다.
    var onColumnLoad: ((URL) -> Void)? { get set }
    /// 컬럼을 읽지 못했을 때.
    var onLoadError: ((URL, Error) -> Void)? { get set }
    /// 보이는 폴더 컬럼들의 폴더, 첫 컬럼부터(실시간 갱신이 지켜볼 폴더).
    var columnDirectories: [URL] { get }
    var showsHiddenFiles: Bool { get set }
    func showPath(_ url: URL, root: URL?)
    /// 모든 컬럼을 다시 읽는다(⌘R). 선택은 URL로 유지한다.
    func reload()
    /// 그 폴더의 컬럼만 다시 읽는다(실시간 갱신, 작업 뒤). 보이지 않으면 아무것도 하지 않는다.
    func reloadColumn(_ directory: URL)
}

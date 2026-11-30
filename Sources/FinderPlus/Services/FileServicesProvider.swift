import AppKit

/// 시스템 서비스 메뉴(서비스, 빠른 동작)에 "선택한 파일"을 내주는 쪽.
///
/// 서비스 메뉴는 앱 메뉴의 "서비스"를 열 때(그리고 선택이 바뀔 때) 응답자 체인의 첫 응답자부터
/// `validRequestor(forSendType:returnType:)`를 물어, 보낼 수 있다고 답한 객체에 `writeSelection(to:types:)`로
/// 클립보드에 선택을 쓰게 한 뒤 서비스를 실행한다. 이 클래스는 그 두 호출을 맡는다.
///
/// 목록 뷰가 할 일(3줄):
/// ```swift
/// // 1) 프로퍼티: [weak self]로 선택을 돌려준다(순환 참조 방지).
/// private lazy var servicesProvider = FileServicesProvider { [weak self] in self?.selectedFileURLs ?? [] }
///
/// // 2) NSResponder 오버라이드: 제공자가 답하면 그것을, 아니면 기존 동작을 따른다.
/// override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
///                              returnType: NSPasteboard.PasteboardType?) -> Any? {
///     servicesProvider.validRequestor(forSendType: sendType, returnType: returnType)
///         ?? super.validRequestor(forSendType: sendType, returnType: returnType)
/// }
/// ```
/// 그리고 앱 메뉴에 `SystemServices.install(into:at:)`를 한 번 불러 서비스 메뉴를 만든다.
@MainActor
final class FileServicesProvider: NSObject, @preconcurrency NSServicesMenuRequestor {
    private let selectedURLs: () -> [URL]

    /// - Parameter selectedURLs: 지금 선택된 항목. 파일 URL이 아닌 것은 무시한다. 불릴 때마다 최신 선택을 돌려줘야 한다.
    init(selectedURLs: @escaping () -> [URL]) {
        self.selectedURLs = selectedURLs
        super.init()
    }

    /// 선택이 있고 서비스가 보내려는 형식을 우리가 쓸 수 있으면 `self`, 아니면 nil.
    /// 우리는 파일을 내보내기만 하므로 `returnType`(결과를 받아 붙이는 서비스)이 있으면 nil이다.
    func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        guard returnType == nil,
              let sendType, SystemServices.sendTypes.contains(sendType),
              !fileURLs().isEmpty else { return nil }
        return self
    }

    /// 서비스가 요청한 형식으로 선택한 파일을 클립보드에 쓴다. 하나라도 썼으면 true.
    /// 파일 URL(`public.file-url`, 항목마다 하나)과 옛 방식 경로 목록(`NSFilenamesPboardType`)을 지원한다.
    @objc func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let urls = fileURLs()
        let wanted = types.filter(SystemServices.sendTypes.contains)
        guard !urls.isEmpty, !wanted.isEmpty else { return false }

        pboard.clearContents()
        if wanted.contains(.fileURL) {
            guard pboard.writeObjects(urls.map { $0 as NSURL }) else { return false }
        }
        if wanted.contains(SystemServices.filenamesType) {
            if !wanted.contains(.fileURL) { pboard.declareTypes([SystemServices.filenamesType], owner: nil) }
            else { pboard.addTypes([SystemServices.filenamesType], owner: nil) }
            guard pboard.setPropertyList(urls.map(\.path), forType: SystemServices.filenamesType) else { return false }
        }
        return true
    }

    private func fileURLs() -> [URL] {
        selectedURLs().filter(\.isFileURL)
    }
}

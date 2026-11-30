import AppKit
import FinderPlusCore

/// 다른 앱이 보낸 "폴더 열기"·"Finder에서 보기" 요청을 `OpenRequest`로 바꿔 전달한다.
///
/// 연결 방법(AppDelegate). 이 객체는 AppDelegate가 계속 들고 있어야 한다
/// (`NSAppleEventManager`는 핸들러를 붙잡지 않아서, 해제되면 이벤트가 해제된 객체로 간다):
/// - `applicationWillFinishLaunching`에서 `install()`.
/// - `application(_:open:)`에서 `handle(openingURLs:)`.
/// - `onRequest`에서 폴더를 열거나 선택한다. 앱이 막 켜진 경우에도 오므로 창이 준비된 뒤에 처리하도록 한다.
///
/// 받는 경로 두 가지:
/// 1. 일반 열기(`odoc` Apple 이벤트 → `application(_:open:)`): Info.plist에 폴더 문서 형식(`CFBundleDocumentTypes`의
///    `public.folder`·`public.volume`, 역할 Viewer, 순위 Alternate)이 있어야 온다. `file:` URL 스킴(`CFBundleURLTypes`)은 넣지 않는다:
///    Launch Services는 `file:` URL을 스킴이 아니라 콘텐츠 형식으로 보내고, 스킴을 가로채면 일반 파일 열기까지 영향을 준다.
/// 2. "Finder에서 보기": Finder의 `reveal`에 해당하는 `misc`/`mvis` Apple 이벤트. `NSFileViewer`로 지정된 앱이
///    `NSWorkspace.activateFileViewerSelecting`의 요청을 이 이벤트로 받는 것으로 알려져 있으나, 이 환경에서는 실제 전달을
///    확인하지 못했다. 이벤트의 직접 매개변수가 파일 URL 목록이 아니면(객체 지정자 등) 읽지 못하고 무시한다.
final class OpenRequestHandler: NSObject {
    /// 요청이 올 때마다 부른다(메인 스레드).
    var onRequest: ((OpenRequest) -> Void)?

    private let parser: OpenRequestParser
    private var isInstalled = false

    init(parser: OpenRequestParser = OpenRequestParser()) {
        self.parser = parser
    }

    // MARK: - 입력

    /// `application(_:open:)`에서 부른다.
    func handle(openingURLs urls: [URL]) {
        parser.requests(opening: urls).forEach { onRequest?($0) }
    }

    /// "Finder에서 보기" 이벤트를 받도록 등록한다.
    func install() {
        guard !isInstalled else { return }
        isInstalled = true
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleReveal(_:withReplyEvent:)),
            forEventClass: Self.fourCC("misc"), andEventID: Self.fourCC("mvis"))
    }

    func uninstall() {
        guard isInstalled else { return }
        isInstalled = false
        NSAppleEventManager.shared().removeEventHandler(forEventClass: Self.fourCC("misc"), andEventID: Self.fourCC("mvis"))
    }

    func handle(revealingURLs urls: [URL]) {
        parser.requests(revealing: urls).forEach { onRequest?($0) }
    }

    // MARK: - Apple 이벤트

    @objc private func handleReveal(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let direct = event.paramDescriptor(forKeyword: Self.fourCC("----")) else { return }
        handle(revealingURLs: Self.fileURLs(in: direct))
    }

    /// 직접 매개변수(파일 하나 또는 목록)에서 파일 URL을 꺼낸다. 읽을 수 없는 항목은 건너뛴다.
    static func fileURLs(in descriptor: NSAppleEventDescriptor) -> [URL] {
        let items: [NSAppleEventDescriptor] = descriptor.numberOfItems > 0 && descriptor.descriptorType == fourCC("list")
            ? (1...descriptor.numberOfItems).compactMap { descriptor.atIndex($0) }
            : [descriptor]
        return items.compactMap { item in
            item.fileURLValue ?? item.coerce(toDescriptorType: fourCC("furl"))?.fileURLValue
        }
    }

    private static func fourCC(_ text: String) -> FourCharCode {
        text.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) }
    }
}

import AppKit
import DachsniffCore

/// 파일 오려두기·복사하기·붙여넣기(⌘X/⌘C/⌘V, ⌥⌘V).
///
/// 클립보드에는 Finder와 같은 형식(항목마다 파일 URL)으로 올린다. 그래서 여기서 복사한 파일을 Finder에
/// 붙여넣을 수 있고, Finder·다른 앱에서 복사한 파일을 여기에 붙여넣을 수 있다.
/// 잘라내기는 클립보드에 올리는 내용은 복사와 같고, "잘라냈다"는 표시(`CutMarker`)만 이 앱이 따로 갖는다.
/// 표시는 클립보드 변경 번호에 묶여 있어 누가 클립보드를 바꾸면 사라진다(Finder에 붙여넣으면 복사가 된다).
///
/// 앱에 하나만 두고 모든 창이 같이 쓴다. 메인 스레드에서만 쓴다.
final class PasteboardService {
    /// 잘라낸 항목이 바뀌었을 때(새로 잘라냄, 이동으로 붙여넣음, 클립보드가 다른 내용으로 바뀜).
    /// 목록이 흐리게 그린 항목을 다시 그린다.
    static let cutDidChangeNotification = Notification.Name("local.dachsniff.PasteboardService.cutDidChange")

    let pasteboard: NSPasteboard
    private var marker: CutMarker? {
        didSet {
            guard marker != oldValue else { return }
            updateWatch()
            NotificationCenter.default.post(name: Self.cutDidChangeNotification, object: self)
        }
    }
    /// 잘라낸 항목이 있는 동안만 클립보드 변경을 확인한다(`NSPasteboard`는 변경을 알려 주지 않는다).
    private var watchTimer: Timer?
    private var activationToken: NSObjectProtocol?
    private var decoded: (changeCount: Int, urls: [URL])?
    private let asksBeforeReading: (NSPasteboard) -> Bool

    /// - Parameters:
    ///   - pasteboard: 스냅샷 모드에서는 사용자의 클립보드를 건드리지 않게 이름 붙인 클립보드를 넘긴다.
    ///   - asksBeforeReading: 붙여넣기가 아닌데 내용을 읽으면 macOS가 사용자에게 묻거나 막는지.
    init(
        pasteboard: NSPasteboard = .general,
        asksBeforeReading: @escaping (NSPasteboard) -> Bool = PasteboardService.asksBeforeReading
    ) {
        self.pasteboard = pasteboard
        self.asksBeforeReading = asksBeforeReading
        activationToken = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.checkForExternalChange()
        }
    }

    deinit {
        watchTimer?.invalidate()
        if let activationToken {
            NotificationCenter.default.removeObserver(activationToken)
        }
    }

    // MARK: - 올리기

    func copy(_ urls: [URL]) {
        guard write(urls) != nil else { return }
        marker = nil
    }

    func cut(_ urls: [URL]) {
        guard let changeCount = write(urls) else { return }
        marker = CutMarker(urls: urls, changeCount: changeCount)
    }

    /// 쓰고 난 뒤의 변경 번호. 쓰지 못했으면 nil.
    private func write(_ urls: [URL]) -> Int? {
        guard !urls.isEmpty else { return nil }
        pasteboard.clearContents()
        guard pasteboard.writeObjects(urls.map { $0 as NSURL }) else { return nil }
        let changeCount = pasteboard.changeCount
        // 직접 올린 것은 클립보드에서 다시 읽지 않아도 안다.
        decoded = (changeCount, urls)
        return changeCount
    }

    // MARK: - 붙여넣기

    /// 클립보드에 있는 파일. 파일이 아닌 내용(글자 등)은 무시한다.
    /// 메뉴 단축키를 누를 때마다 물으므로, 파일 수만 개를 복사해 둔 동안 매번 다시 풀지 않는다.
    var fileURLs: [URL] {
        // 번호를 먼저 읽는다. 읽는 사이 바뀐 내용을 새 번호의 것으로 기억하지 않게.
        let changeCount = pasteboard.changeCount
        if let decoded, decoded.changeCount == changeCount { return decoded.urls }
        let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        let urls = (objects as? [URL]) ?? []
        decoded = (changeCount, urls)
        return urls
    }

    /// 붙여넣기 메뉴를 켤지.
    ///
    /// 메뉴를 열기만 해도 불린다. 다른 앱이 올린 내용을 이때 읽으면 macOS가 클립보드 접근을 허용할지 물을 수 있으므로,
    /// 그런 때는 묻지 않고 알 수 있는 형식만 본다. 파일이 남아 있는지는 붙여넣을 때 확인한다.
    var canPaste: Bool {
        checkForExternalChange()
        if decoded?.changeCount != pasteboard.changeCount, asksBeforeReading(pasteboard) {
            return pasteboard.types?.contains(.fileURL) == true
        }
        return PastePlanner.canTransfer(fileURLs: fileURLs, cut: marker, changeCount: pasteboard.changeCount)
    }

    /// 지금 붙여넣으면 할 일. 붙여넣을 파일이 없으면 nil.
    /// - Parameter forceMove: ⌥⌘V("항목을 여기로 이동").
    func pendingTransfer(forceMove: Bool) -> PendingTransfer? {
        checkForExternalChange()
        return PastePlanner.pendingTransfer(
            fileURLs: fileURLs, cut: marker, changeCount: pasteboard.changeCount, forceMove: forceMove
        )
    }

    /// 작업이 끝날 때까지 같은 잘라내기를 두 번 붙여넣지 않는다.
    func beginPaste(_ transfer: PendingTransfer) -> Int? {
        checkForExternalChange()
        guard transfer.clearsAfterPaste, marker?.beginPaste() == true else { return nil }
        return marker?.changeCount
    }

    func beginRetry(changeCount: Int) -> Bool {
        checkForExternalChange()
        // 클립보드가 바뀌었다면 재시도 자체는 허용하되 새 표시는 건드리지 않는다.
        guard marker?.changeCount == changeCount else { return true }
        return marker?.beginPaste() == true
    }

    func finishPaste(changeCount: Int, result: FileOperationResult) {
        guard marker?.changeCount == changeCount else { return }
        marker = marker?.finishing(result, changeCount: pasteboard.changeCount)
    }

    /// 사용자가 붙여넣는 동작이 아니면 묻거나 막는 클립보드인지. 이름 붙인 클립보드는 묻지 않는다.
    static func asksBeforeReading(_ pasteboard: NSPasteboard) -> Bool {
        guard #available(macOS 15.4, *), pasteboard.name == .general else { return false }
        return pasteboard.accessBehavior != .alwaysAllow
    }

    // MARK: - 잘라낸 항목

    /// 목록에서 흐리게 그릴 항목인지.
    func isCut(_ url: URL) -> Bool {
        guard let marker, marker.isCurrent(changeCount: pasteboard.changeCount) else { return false }
        return marker.contains(url)
    }

    var hasCutItems: Bool {
        marker?.isCurrent(changeCount: pasteboard.changeCount) == true
    }

    /// 클립보드가 바뀌었으면 잘라내기 표시를 지운다.
    func checkForExternalChange() {
        if let marker, !marker.isCurrent(changeCount: pasteboard.changeCount) {
            self.marker = nil
        }
    }

    private func updateWatch() {
        if marker == nil {
            watchTimer?.invalidate()
            watchTimer = nil
        } else if watchTimer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                self?.checkForExternalChange()
            }
            timer.tolerance = 0.5
            RunLoop.main.add(timer, forMode: .common)
            watchTimer = timer
        }
    }
}

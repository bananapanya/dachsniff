import AppKit
import DachsniffCore

/// 앱 전체가 같이 쓰는 태그 읽기·쓰기 창구. 디스크 작업은 백그라운드 직렬 큐에서 하고 결과만 메인에서 알린다.
///
/// 태그를 바꾸면 `didChangeNotification`을 보낸다(userInfo `changedURLsKey`: 바뀐 `[URL]`).
/// 목록은 이 알림을 받아 해당 행의 장식을 다시 읽으면 된다.
final class TagCenter {
    static let didChangeNotification = Notification.Name("local.dachsniff.TagCenter.didChange")
    /// userInfo 키. 값은 태그가 실제로 바뀐 `[URL]`.
    static let changedURLsKey = "urls"

    static let shared = TagCenter(customTags: CustomTagStore(fileURL: AppStorage.fileURL("custom-tags.json")))

    /// 사용자가 만든 태그. 새 이름으로 태그를 붙이면 여기에 기억된다.
    let customTags: CustomTagStore

    private let service = TagService()
    private let queue = DispatchQueue(label: "local.dachsniff.tags", qos: .userInitiated)

    init(customTags: CustomTagStore) {
        self.customTags = customTags
    }

    /// 고를 수 있는 태그: 표준 색 태그 뒤에 사용자 태그.
    var knownTags: [FinderTag] {
        TagCatalog.available(custom: customTags.tags)
    }

    // MARK: - 읽기

    /// 선택 항목들의 태그를 백그라운드에서 읽어 메인에서 돌려준다.
    func loadSelection(_ urls: [URL], completion: @escaping (TagSelection) -> Void) {
        let service = service
        queue.async {
            let selection = TagSelection(urls.map { service.tags(of: $0) })
            DispatchQueue.main.async { completion(selection) }
        }
    }

    // MARK: - 쓰기

    /// Finder의 색 점 누르기: 모든 항목이 가졌으면 빼고, 아니면 모두에 더한다.
    func toggle(
        _ tag: FinderTag,
        on urls: [URL],
        current: TagSelectionState,
        errorWindow: NSWindow? = nil,
        completion: ((TagSelection) -> Void)? = nil
    ) {
        if current.togglingAdds {
            apply(adding: [tag], removing: [], to: urls, errorWindow: errorWindow, completion: completion)
        } else {
            apply(adding: [], removing: [tag], to: urls, errorWindow: errorWindow, completion: completion)
        }
    }

    /// 여러 항목에 태그를 더하고 뺀다. 실패한 항목은 오류 창으로 알리고 나머지는 그대로 적용한다.
    ///
    /// - Parameter completion: 적용 뒤 다시 읽은 선택 상태(메인 스레드).
    func apply(
        adding added: [FinderTag],
        removing removed: [FinderTag],
        to urls: [URL],
        errorWindow: NSWindow? = nil,
        completion: ((TagSelection) -> Void)? = nil
    ) {
        guard !urls.isEmpty, !(added.isEmpty && removed.isEmpty) else { return }
        customTags.remember(added)
        let service = service
        PendingMetadataWrites.run(on: queue) {
            let results = added.map { service.addTag($0, to: urls) } + removed.map { service.removeTag($0, from: urls) }
            var seen = Set<URL>()
            let changed = results.flatMap { result in
                result.succeeded.filter { seen.insert($0).inserted }
            }
            let errors = results.flatMap { $0.failed.map(\.error) }
            // 메뉴의 색 점처럼 결과를 받을 화면이 없으면 모든 항목의 태그를 다시 읽을 필요가 없다.
            let selection = completion.map { _ in TagSelection(urls.map { service.tags(of: $0) }) }
            DispatchQueue.main.async {
                if !changed.isEmpty {
                    NotificationCenter.default.post(
                        name: Self.didChangeNotification, object: self, userInfo: [Self.changedURLsKey: changed])
                }
                ErrorPresenter.present(Self.uniqueByFile(errors), in: errorWindow)
                if let selection { completion?(selection) }
            }
        }
    }

    /// 같은 항목의 여러 실패(태그마다 한 번씩)를 하나로 줄인다.
    private static func uniqueByFile(_ errors: [FileAttributeError]) -> [Error] {
        var seen = Set<String>()
        return errors.filter { seen.insert($0.fileName).inserted }
    }
}

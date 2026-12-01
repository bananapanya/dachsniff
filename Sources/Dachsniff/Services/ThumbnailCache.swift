import AppKit
import QuickLookThumbnailing
import DachsniffCore

/// 썸네일 요청 하나. 셀이 재사용되거나 화면 밖으로 나가면 `cancel()`한다.
/// 같은 썸네일을 기다리는 요청이 모두 취소되면 생성도 취소된다.
final class ThumbnailRequest {
    fileprivate let id = UUID()
    fileprivate var onCancel: ((UUID) -> Void)?

    func cancel() {
        let onCancel = self.onCancel
        self.onCancel = nil
        onCancel?(id)
    }

    deinit { cancel() }
}

/// Quick Look 썸네일의 생성과 메모리 캐시. 메인 스레드에서만 쓴다.
///
/// - 열쇠는 경로 + 수정일 + 픽셀 크기 단계(`ThumbnailSizing`). 파일이 바뀌면 수정일이 달라 새로 만든다.
/// - 캐시는 `NSCache`로 픽셀 수만큼 비용을 매겨 상한(`costLimit`)을 넘으면 오래된 것부터 버린다.
/// - 같은 열쇠의 요청이 진행 중이면 생성을 다시 하지 않고 기다리는 쪽에 붙인다.
/// - 썸네일이 없는 파일(Quick Look 실패)은 기억해 두고 아이콘을 쓴다. 폴더는 요청하지 않는다.
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    private struct Key: Hashable {
        let path: String
        let modifiedAt: Date?
        let pixels: Int
    }

    private final class KeyBox: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int { key.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? KeyBox)?.key == key }
    }

    private struct Pending {
        let request: QLThumbnailGenerator.Request
        /// 만들면 이미지, 만들 수 없으면 nil로 부른다.
        var waiters: [UUID: (NSImage?) -> Void]
    }

    private let generator: QLThumbnailGenerator
    private let images = NSCache<KeyBox, NSImage>()
    /// 썸네일이 없는 파일. 크기와 무관하므로 픽셀 단계 0으로 둔다.
    private let failures = NSCache<KeyBox, NSNull>()
    private var pending: [Key: Pending] = [:]
    /// `thumbnail(for:size:scale:completion:)`의 요청. 부른 쪽이 붙잡지 않으므로 끝날 때까지 여기서 붙잡는다.
    private var detached: [UUID: ThumbnailRequest] = [:]

    init(costLimit: Int = 256 << 20, generator: QLThumbnailGenerator = .shared) {
        self.generator = generator
        images.totalCostLimit = costLimit
        failures.countLimit = 20_000
    }

    // MARK: - 조회

    /// 파일 아이콘(즉시 쓸 자리 표시). 아이콘 읽기는 멈출 수 있어 `MetadataLookup`(백그라운드, 캐시)을 거친다.
    /// 늦으면 종류 아이콘을 돌려주고, 읽히면 탐색 화면이 `refreshDecorations`로 바꾼다.
    func icon(for item: FileItem) -> NSImage {
        MetadataLookup.icons.icon(for: item)
    }

    /// 지금 보여 줄 이미지. 맞는 크기의 썸네일, 다른 크기의 썸네일, 아이콘 순으로 찾는다.
    /// `isFinal`이 true면 더 나은 이미지가 없으므로 요청할 필요가 없다.
    func image(for item: FileItem, pointSize: CGFloat, scale: CGFloat) -> (image: NSImage, isFinal: Bool) {
        guard wantsThumbnail(item) else { return (icon(for: item), true) }
        let key = self.key(for: item, pointSize: pointSize, scale: scale)
        if let image = images.object(forKey: KeyBox(key)) { return (image, true) }
        for pixels in ThumbnailSizing.fallbackBuckets(around: key.pixels) {
            let other = Key(path: key.path, modifiedAt: key.modifiedAt, pixels: pixels)
            if let image = images.object(forKey: KeyBox(other)) { return (image, false) }
        }
        return (icon(for: item), false)
    }

    // MARK: - 요청

    /// 썸네일을 만들어 `completion`에 넘긴다(메인 스레드, 만들었을 때만 한 번).
    /// 캐시에 있거나 만들 수 없는 파일이면 nil을 돌려주고 아무것도 하지 않는다. 돌려받은 요청은 붙잡고 있어야 한다.
    func requestThumbnail(
        for item: FileItem, pointSize: CGFloat, scale: CGFloat,
        completion: @escaping (NSImage) -> Void
    ) -> ThumbnailRequest? {
        request(item, pointSize: pointSize, scale: scale) { image in
            if let image { completion(image) }
        }
    }

    /// `FilePreviewImages.provider` 모양의 요청(미리보기 컬럼·미리보기 패널). `completion`은 메인 스레드에서 한 번 불리며,
    /// 썸네일이 없는 파일(폴더, Quick Look 실패)이면 nil이다. 요청은 끝날 때까지 캐시가 붙잡는다.
    func thumbnail(for url: URL, size: CGSize, scale: CGFloat, completion: @escaping (NSImage?) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        // 항목 속성 읽기(stat)는 동의 대기·응답 없는 볼륨에서 멈추므로 백그라운드에서 한다. 결과는 언제나 나중에 메인에서 넘긴다.
        Self.statQueue.async { [weak self] in
            let item = DirectoryLoader().item(at: url)
            DispatchQueue.main.async {
                guard let self, let item else { return completion(nil) }
                self.thumbnail(for: item, size: size, scale: scale, completion: completion)
            }
        }
    }

    /// 미리보기 경로 읽기. 멈춘 항목 하나가 다른 미리보기를 막지 않도록 동시 큐를 쓴다.
    private static let statQueue = DispatchQueue(label: "Dachsniff.ThumbnailCache.stat", qos: .userInitiated, attributes: .concurrent)

    private func thumbnail(for item: FileItem, size: CGSize, scale: CGFloat, completion: @escaping (NSImage?) -> Void) {
        let pointSize = max(size.width, size.height)
        guard wantsThumbnail(item) else { return completion(nil) }
        let key = self.key(for: item, pointSize: pointSize, scale: scale)
        if let image = images.object(forKey: KeyBox(key)) { return completion(image) }
        var token: ThumbnailRequest?
        token = request(item, pointSize: pointSize, scale: scale) { [weak self] image in
            if let id = token?.id { self?.detached[id] = nil }
            completion(image)
        }
        if let token { detached[token.id] = token }
    }

    private func request(
        _ item: FileItem, pointSize: CGFloat, scale: CGFloat, completion: @escaping (NSImage?) -> Void
    ) -> ThumbnailRequest? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard wantsThumbnail(item) else { return nil }
        let key = self.key(for: item, pointSize: pointSize, scale: scale)
        guard images.object(forKey: KeyBox(key)) == nil else { return nil }

        let token = ThumbnailRequest()
        token.onCancel = { [weak self] id in self?.removeWaiter(id, for: key) }
        if pending[key] != nil {
            pending[key]?.waiters[token.id] = completion
            return token
        }

        let pixelScale = max(scale, 1)
        let side = CGFloat(key.pixels) / pixelScale
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: side, height: side),
            scale: pixelScale, representationTypes: .thumbnail
        )
        // Finder처럼 문서는 종이 테두리, 사진은 얇은 테두리를 붙인다(흰 문서가 배경에 묻히지 않게).
        request.iconMode = true
        pending[key] = Pending(request: request, waiters: [token.id: completion])
        generator.generateBestRepresentation(for: request) { [weak self] representation, _ in
            // 이미지 변환까지 백그라운드에서 하고, 결과만 메인 스레드로 넘긴다.
            let image = representation?.nsImage
            DispatchQueue.main.async {
                self?.finish(key, request: request, image: image)
            }
        }
        return token
    }

    /// 캐시를 비운다(메모리 경고, 설정 변경 등).
    func removeAll() {
        images.removeAllObjects()
        failures.removeAllObjects()
    }

    // MARK: - 내부

    private func wantsThumbnail(_ item: FileItem) -> Bool {
        guard !item.isBrowsable else { return false }
        let failureKey = Key(path: item.url.path, modifiedAt: item.modifiedAt, pixels: 0)
        return failures.object(forKey: KeyBox(failureKey)) == nil
    }

    private func key(for item: FileItem, pointSize: CGFloat, scale: CGFloat) -> Key {
        let pixels = ThumbnailSizing.bucket(forPoints: Double(pointSize), scale: Double(scale))
        return Key(path: item.url.path, modifiedAt: item.modifiedAt, pixels: pixels)
    }

    private func finish(_ key: Key, request: QLThumbnailGenerator.Request, image: NSImage?) {
        // 취소된 뒤 같은 열쇠로 새 요청이 시작됐으면 그 요청의 기다리는 쪽은 건드리지 않는다.
        // 취소된 요청이 그래도 만든 이미지는 캐시에 넣는다(곧 다시 필요할 가능성이 높다).
        let isCurrent = pending[key]?.request === request
        let waiters = isCurrent ? (pending.removeValue(forKey: key)?.waiters ?? [:]) : [:]
        guard let image else {
            // 취소로 끝난 경우는 실패로 기억하지 않는다.
            if isCurrent {
                failures.setObject(NSNull(), forKey: KeyBox(Key(path: key.path, modifiedAt: key.modifiedAt, pixels: 0)))
            }
            for completion in waiters.values {
                completion(nil)
            }
            return
        }
        images.setObject(image, forKey: KeyBox(key), cost: cost(of: image, pixels: key.pixels))
        for completion in waiters.values {
            completion(image)
        }
    }

    private func removeWaiter(_ id: UUID, for key: Key) {
        guard var entry = pending[key] else { return }
        entry.waiters[id] = nil
        if entry.waiters.isEmpty {
            pending[key] = nil
            generator.cancel(entry.request)
        } else {
            pending[key] = entry
        }
    }

    private func cost(of image: NSImage, pixels: Int) -> Int {
        let rep = image.representations.first
        let width = rep?.pixelsWide ?? pixels, height = rep?.pixelsHigh ?? pixels
        return max(width * height * 4, 1)
    }
}

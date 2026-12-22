import AppKit
import QuickLookThumbnailing
import DachsniffCore

/// 미리보기 컬럼·미리보기 패널은 이미 읽은 파일 속성으로 썸네일을 요청한다.
enum FilePreviewImages {
    static func request(_ item: FileItem, side: CGFloat, scale: CGFloat,
                        completion: @escaping (NSImage) -> Void) -> ThumbnailRequest? {
        let cache = ThumbnailCache.shared
        let result = cache.image(for: item, pointSize: side, scale: scale, style: .preview)
        if result.isFinal {
            completion(result.image)
            return nil
        }
        return cache.requestThumbnail(
            for: item, pointSize: side, scale: scale, style: .preview, priority: true, completion: completion)
    }

    /// 파일 아이콘. 메인 스레드에서 부른다. 아이콘 읽기는 멈출 수 있어 잠깐만 기다리고, 늦으면 종류 아이콘을 쓴다.
    static func icon(for url: URL) -> NSImage {
        MetadataLookup.icons.value(forPath: url.path) {
            BoundedLookup<NSImage>.typeIcon(for: url, isDirectory: url.hasDirectoryPath, isBrowsable: url.hasDirectoryPath)
        }
    }

    /// QLThumbnailGenerator로 만든 썸네일. 아이콘 표현은 받지 않는다(아이콘은 호출자가 이미 보여 준다).
    static func quickLookThumbnail(_ url: URL, size: CGSize, scale: CGFloat, completion: @escaping (NSImage?) -> Void) {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: size, scale: scale, representationTypes: [.lowQualityThumbnail, .thumbnail])
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            let image = representation?.nsImage
            DispatchQueue.main.async { completion(image) }
        }
    }
}

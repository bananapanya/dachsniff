import AppKit
import QuickLookThumbnailing

/// 미리보기 컬럼·미리보기 패널이 쓰는 그림.
///
/// 썸네일은 `provider` 함수 하나로만 얻는다. 기본은 아이콘·갤러리 보기와 같이 쓰는 `ThumbnailCache.shared`다.
enum FilePreviewImages {
    /// `url`의 썸네일을 `size`(포인트) 안에 맞춰 만든다. `completion`은 메인 스레드에서 한 번 불리며,
    /// 썸네일을 만들 수 없으면 nil(호출자는 아이콘을 쓴다).
    typealias Provider = (_ url: URL, _ size: CGSize, _ scale: CGFloat, _ completion: @escaping (NSImage?) -> Void) -> Void

    static var provider: Provider = { url, size, scale, completion in
        ThumbnailCache.shared.thumbnail(for: url, size: size, scale: scale, completion: completion)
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

import AppKit
import FinderPlusCore
import UniformTypeIdentifiers

/// 선택한 파일들을 열 수 있는 앱을 NSWorkspace에서 찾아 `OpenWithAppList`로 정리한다.
struct OpenWithLookup {
    var workspace: NSWorkspace = .shared

    /// 모든 파일을 열 수 있는 앱만, 기본 앱이 맨 앞에 오도록.
    /// 같은 종류(UTI)의 파일은 한 번만 조회해 많은 파일을 골라도 느려지지 않는다.
    func entries(for urls: [URL]) -> [OpenWithEntry] {
        let representatives = Self.representatives(of: urls)
        guard !representatives.isEmpty else { return [] }

        let defaultURL = OpenWithAppList.commonDefault(representatives.map { workspace.urlForApplication(toOpen: $0) })
        let common = OpenWithAppList.commonApplications(representatives.map { workspace.urlsForApplications(toOpen: $0) })
        return OpenWithAppList.entries(
            defaultApp: defaultURL.map(describe),
            candidates: common.map(describe)
        )
    }

    /// 메뉴 항목에 쓸 16pt 아이콘.
    func icon(for app: OpenWithApp) -> NSImage {
        let image = (workspace.icon(forFile: app.url.path).copy() as? NSImage) ?? NSImage()
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    // MARK: - 앱 정보

    private func describe(_ appURL: URL) -> OpenWithApp {
        let bundle = Bundle(url: appURL)
        let info = bundle?.infoDictionary ?? [:]
        let version = (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String)
        return OpenWithApp(
            url: appURL,
            bundleID: bundle?.bundleIdentifier,
            name: Self.displayName(of: appURL),
            version: version
        )
    }

    /// Finder가 보여 주는 이름(현지화된 이름). `.app` 확장자는 뗀다.
    static func displayName(of appURL: URL) -> String {
        let name = FileManager.default.displayName(atPath: appURL.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    // MARK: - 조회 대상 줄이기

    /// 종류(UTI, 없으면 확장자)와 폴더 여부가 같은 파일은 하나만 남긴다.
    private static func representatives(of urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { url in
            let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
            let type = values?.contentType?.identifier ?? "ext:\(url.pathExtension.lowercased())"
            return seen.insert("\(type)|\(values?.isDirectory ?? false)").inserted
        }
    }
}

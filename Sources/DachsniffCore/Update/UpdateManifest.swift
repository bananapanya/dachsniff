import Foundation

/// 릴리스에 함께 올리는 `latest.json`. `Scripts/build-app.sh --notarize`가 만든다.
public struct UpdateManifest: Codable, Equatable {
    public var version: String
    /// 앱을 담은 zip.
    public var url: URL
    /// zip의 SHA-256(16진수 64자).
    public var sha256: String
    public var minimumSystemVersion: String?

    public init(version: String, url: URL, sha256: String, minimumSystemVersion: String? = nil) {
        self.version = version
        self.url = url
        self.sha256 = sha256
        self.minimumSystemVersion = minimumSystemVersion
    }

    public enum Failure: Error, Equatable {
        case malformed
        case insecureURL
    }

    /// 읽고 값의 형식까지 확인한다. 내려받을 주소는 HTTPS여야 한다(`allowsFileURL`은 개발용 확인에서만).
    public static func decode(_ data: Data, allowsFileURL: Bool = false) throws -> UpdateManifest {
        guard let manifest = try? JSONDecoder().decode(UpdateManifest.self, from: data),
              AppVersion(manifest.version) != nil,
              manifest.sha256.utf8.count == 64, manifest.sha256.allSatisfy(\.isHexDigit) else { throw Failure.malformed }
        if let minimum = manifest.minimumSystemVersion, AppVersion(minimum) == nil { throw Failure.malformed }
        guard manifest.url.scheme == "https" || (allowsFileURL && manifest.url.isFileURL) else { throw Failure.insecureURL }
        return manifest
    }

    /// 지금 버전보다 새롭고 이 macOS에서 돌아가는지.
    public func isUpdate(for current: AppVersion, system: AppVersion) -> Bool {
        guard let version = AppVersion(version), version > current else { return false }
        guard let minimum = minimumSystemVersion.flatMap(AppVersion.init) else { return true }
        return minimum <= system
    }
}

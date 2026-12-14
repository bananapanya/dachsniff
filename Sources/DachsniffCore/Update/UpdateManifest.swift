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

    public enum Availability: Equatable {
        case upToDate
        case newerInstalled
        case requiresSystem(String)
        case available
    }

    /// 새 버전이 있어도 이 Mac에서 실행할 수 없다면 그 이유를 따로 안내한다.
    public func availability(for current: AppVersion, system: AppVersion) -> Availability {
        guard let release = AppVersion(version), release != current else { return .upToDate }
        guard release > current else { return .newerInstalled }
        if let minimum = minimumSystemVersion.flatMap(AppVersion.init), minimum > system {
            return .requiresSystem(minimum.description)
        }
        return .available
    }

    public func isUpdate(for current: AppVersion, system: AppVersion) -> Bool {
        availability(for: current, system: system) == .available
    }
}

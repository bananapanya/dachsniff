import CryptoKit
import Foundation
import DachsniffCore

/// 확인을 마치고 설치만 남은 새 버전.
struct PreparedUpdate: Equatable {
    let version: String
    let app: URL
}

/// 내려받은 zip을 확인해 풀어 두고, 실행 중인 앱 번들과 바꾼다. 디스크를 읽으므로 `prepare`는 백그라운드에서 부른다.
struct UpdateInstaller {
    /// 바꿀 앱(실행 중인 번들).
    let target: URL
    /// 새 버전을 풀어 두는 폴더. 종료할 때 설치하므로 며칠 남아 있을 수 있어 임시 폴더를 쓰지 않는다.
    let directory: URL

    var archive: URL { directory.appendingPathComponent("update.zip") }

    /// 내려받기 전에 부른다. 앞서 받은 것을 지운다.
    func reset() throws {
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// 설치를 마친 뒤나 쓸모없어진 것을 지운다.
    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// `archive`의 해시를 확인하고 풀어, 서명과 버전까지 확인한다.
    func prepare(_ manifest: UpdateManifest) throws -> PreparedUpdate {
        guard try Self.sha256(of: archive) == manifest.sha256.lowercased() else { throw UpdateError.checksumMismatch }
        let unpacked = directory.appendingPathComponent("unpacked", isDirectory: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", archive.path, unpacked.path]
        try ditto.run()
        ditto.waitUntilExit()
        let app = unpacked.appendingPathComponent("Dachsniff.app", isDirectory: true)
        guard ditto.terminationStatus == 0,
              (try? app.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
            throw UpdateError.unpackFailed
        }
        try? FileManager.default.removeItem(at: archive)
        let update = PreparedUpdate(version: manifest.version, app: app)
        try verify(update)
        return update
    }

    /// 앱을 바꾼다. 실행 중인 프로세스는 옛 파일을 계속 쓰므로 바꾼 뒤 곧 종료해야 한다. 실패하면 옛 앱이 그대로 남는다.
    func install(_ update: PreparedUpdate) throws {
        // 풀어 둔 뒤 시간이 지났을 수 있으므로 다시 확인한다.
        try verify(update)
        // 기다리는 동안 사용자가 더 최신 앱을 직접 설치했을 수 있다.
        guard let installed = InstallMover.version(of: target), let incoming = AppVersion(update.version) else {
            throw UpdateError.wrongVersion
        }
        guard incoming > installed else {
            cleanUp()
            return
        }
        let files = FileManager.default
        // 바꾸기는 같은 볼륨에서만 한 번에 된다.
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { try? files.removeItem(at: staging) }
        let staged = staging.appendingPathComponent(target.lastPathComponent, isDirectory: true)
        try files.moveItem(at: update.app, to: staged)
        _ = try files.replaceItemAt(target, withItemAt: staged, options: .usingNewMetadataOnly)
        cleanUp()
    }

    /// 서명과 버전. 버전까지 보아야 옛 버전의 정상 서명된 zip으로 되돌리지 못한다.
    private func verify(_ update: PreparedUpdate) throws {
        try UpdateSignature.verify(update.app)
        // `Bundle`은 경로별로 캐시되므로 파일을 직접 읽는다.
        let plist = NSDictionary(contentsOf: update.app.appendingPathComponent("Contents/Info.plist"))
        guard plist?["CFBundleShortVersionString"] as? String == update.version else { throw UpdateError.wrongVersion }
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

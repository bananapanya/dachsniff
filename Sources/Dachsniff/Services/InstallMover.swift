import AppKit
import DachsniffCore

/// DMG나 다운로드 폴더에서 실행 중인 앱을 응용 프로그램 폴더로 옮긴다. 이미 설치된 것이 있으면 그 자리의 것을 바꿔
/// 사본이 둘 남지 않게 한다. 쓰는 곳은 `LaunchLocationCheck`.
struct InstallMover {
    /// 실행 중인 번들.
    let source: URL
    /// 놓을 자리(…/Dachsniff.app).
    let destination: URL

    /// 이미 설치된 사본(응용 프로그램 폴더 두 곳 중 먼저 있는 것). 없으면 nil.
    static func existingInstall() -> URL? {
        candidateFolders().map { $0.appendingPathComponent("Dachsniff.app", isDirectory: true) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// 설치된 것이 있으면 그 자리, 없으면 `/Applications`(쓸 수 없으면 `~/Applications`).
    static func defaultDestination() -> URL {
        if let existing = existingInstall() { return existing }
        let system = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let folder = FileManager.default.isWritableFile(atPath: system.path) ? system : candidateFolders()[1]
        return folder.appendingPathComponent("Dachsniff.app", isDirectory: true)
    }

    static func version(of app: URL) -> AppVersion? {
        // `Bundle`은 경로별로 캐시되므로 파일을 직접 읽는다.
        let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        return (plist?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
    }

    /// 이 프로세스 말고 실행 중인 Dachsniff.
    static func otherInstances() -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }

    private static func candidateFolders() -> [URL] {
        [URL(fileURLWithPath: "/Applications", isDirectory: true),
         FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)]
    }

    // MARK: - 옮기기

    /// 다른 Dachsniff를 끝내고, 사본을 놓고, 남은 원본을 치운 뒤 새 자리의 앱을 연다. 성공하면 부른 쪽은 바로 종료한다.
    /// 실패하면 아무것도 바꾸지 않은 채(또는 옛 설치를 그대로 둔 채) 던진다.
    func moveAndRelaunch() throws {
        try Self.quitOtherInstances()
        try place()
        let origin = Self.originalLocation(of: source)
        var volume: String?
        if let origin, let root = InstallLocation.volumeRoot(of: origin.path) {
            // DMG는 이 프로세스가 끝난 뒤 꺼낸다(실행 중인 파일이 그 안에 있다). 외장 디스크에서 실행했으면 그대로 둔다.
            if DiskImageVolume.isDiskImage(URL(fileURLWithPath: root, isDirectory: true)) { volume = root }
        } else if let origin, FileManager.default.isWritableFile(atPath: origin.deletingLastPathComponent().path) {
            // 다운로드 폴더의 원본. 실행 중이어도 옮길 수 있고, 휴지통이라 되돌릴 수 있다.
            try? FileManager.default.trashItem(at: origin, resultingItemURL: nil)
        }
        Self.relaunch(destination, ejecting: volume)
    }

    /// 응용 프로그램 폴더에 있는 앱(`app`)의 격리 표시를 지우고, 이 프로세스가 끝난 뒤 그 자리에서 다시 연다.
    static func reopenInPlace(_ app: URL) throws {
        try quitOtherInstances()
        guard removeQuarantine(app) else { throw MoveError.quarantineNotRemoved }
        relaunch(app, ejecting: nil)
    }

    /// 실행 중인 다른 사본(대개 옛 버전)을 정상 종료시킨다. 종료할 때 창 배치·색인을 저장하므로 잠깐 기다린다.
    private static func quitOtherInstances() throws {
        let others = otherInstances()
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(30)
        while others.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        if others.contains(where: { !$0.isTerminated }) { throw MoveError.otherInstanceStillRunning }
    }

    /// 같은 볼륨의 임시 자리에 복사한 뒤 한 번에 바꾼다. 중간에 실패해도 옛 설치가 반쯤 지워진 채 남지 않는다.
    private func place() throws {
        let files = FileManager.default
        let folder = destination.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: folder, create: true)
        defer { try? files.removeItem(at: staging) }
        let staged = staging.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
        try files.copyItem(at: source, to: staged)
        // 사용자가 이미 이 앱을 열기로 했다(Gatekeeper 확인도 지났다). 옮긴 사본을 열 때 "인터넷에서 받은 앱" 확인을 또 띄우지 않는다.
        Self.removeQuarantine(staged)
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: staged, options: .usingNewMetadataOnly)
        } else {
            try files.moveItem(at: staged, to: destination)
        }
    }

    /// 번들에 표시가 남아 있지 않으면 true.
    @discardableResult
    private static func removeQuarantine(_ app: URL) -> Bool {
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-d", "-r", "com.apple.quarantine", app.path]
        xattr.standardError = FileHandle.nullDevice
        try? xattr.run()
        xattr.waitUntilExit()
        return getxattr(app.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) < 0 && errno == ENOATTR
    }

    /// 격리된 사본(App Translocation)이면 사용자가 실제로 연 원본 자리. 알 수 없으면 nil.
    static func originalLocation(of app: URL) -> URL? {
        guard InstallLocation.isTranslocated(app.path) else { return app }
        // 공개 헤더가 없는 Security 함수라 있을 때만 쓴다. 없으면 원본은 그대로 둔다.
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let symbol = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        typealias OriginalPath = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        let function = unsafeBitCast(symbol, to: OriginalPath.self)
        return function(app as CFURL, nil)?.takeRetainedValue() as URL?
    }

    /// 이 프로세스가 끝나기를 기다렸다가 앱을 열고, DMG에서 실행했으면 그 볼륨을 꺼낸다.
    private static func relaunch(_ app: URL, ejecting volume: String?) {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = [
            "-c",
            "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open \"$2\"; "
                + "if [ -n \"$3\" ]; then /usr/bin/hdiutil detach \"$3\" -quiet || true; fi",
            "sh", String(ProcessInfo.processInfo.processIdentifier), app.path, volume ?? "",
        ]
        try? shell.run()
    }

    enum MoveError: LocalizedError {
        case otherInstanceStillRunning
        case quarantineNotRemoved

        var errorDescription: String? {
            switch self {
            case .otherInstanceStillRunning: return "실행 중인 Dachsniff를 종료한 뒤 다시 시도하세요."
            case .quarantineNotRemoved: return "응용 프로그램 폴더의 Dachsniff를 변경할 권한이 없습니다."
            }
        }
    }
}

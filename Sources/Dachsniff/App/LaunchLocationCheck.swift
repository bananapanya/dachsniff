import AppKit
import DachsniffCore

/// 설치를 잘못한 채(DMG에서 바로, 다운로드 폴더에서, 격리된 사본으로) 실행하면 응용 프로그램 폴더로 옮기기를 권한다.
///
/// 그대로 두면 자동 업데이트가 안 되고, 이미 설치된 Dachsniff와 둘이 함께 떠서 같은 작업 공간·색인 파일을 쓴다.
/// 그래서 실행 중인 사본이 있으면 "옮기지 않고 실행" 대신 "실행 중인 앱 쓰기"를 준다. 개발용 빌드 폴더 등(`.other`)은 묻지 않는다.
enum LaunchLocationCheck {
    /// `applicationDidFinishLaunching` 맨 앞에서 부른다. 계속 실행하면 true. false면 앱이 곧 종료되니 아무것도 만들지 않는다.
    /// - Parameter openedURLs: 이 실행과 함께 온 열기 요청(Dock에 놓은 폴더 등). 다른 사본으로 넘길 때 함께 넘긴다.
    static func run(openedURLs: [URL]) -> Bool {
        guard !DebugSnapshot.isActive, Bundle.main.bundleIdentifier == AppIdentity.bundleID else { return true }
        let source = Bundle.main.bundleURL
        let readOnly = (try? source.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        let location = InstallLocation.classify(bundlePath: source.path, home: NSHomeDirectory(), isOnReadOnlyVolume: readOnly)
        guard location == .misplaced else { return true }

        let destination = InstallMover.defaultDestination()
        let installed = FileManager.default.fileExists(atPath: destination.path) ? InstallMover.version(of: destination) : nil
        let current = InstallMover.version(of: source)
        let running = InstallMover.otherInstances().first
        NSApp.activate(ignoringOtherApps: true)

        // 같은 버전이 이미 설치되어 있으면(설치한 뒤 DMG를 다시 연 경우) 그것을 연다. 받은 DMG가 자동 업데이트된 설치보다
        // 옛 버전이면 바꾸지 않는다.
        if let installed, let current, installed >= current {
            let alert = NSAlert()
            alert.messageText = installed == current
                ? "Dachsniff가 이미 설치되어 있습니다" : "더 새 버전의 Dachsniff가 이미 설치되어 있습니다"
            alert.informativeText = installed == current
                ? "응용 프로그램 폴더의 Dachsniff \(installed)를 엽니다."
                : "응용 프로그램 폴더에 \(installed)이 있습니다. 지금 연 것은 \(current)입니다."
            alert.addButton(withTitle: "설치된 앱 열기")
            alert.addButton(withTitle: "이 버전 실행")
            guard alert.runModal() == .alertFirstButtonReturn else { return true }
            handOff(to: running?.bundleURL ?? destination, urls: openedURLs)
            return false
        }

        let alert = NSAlert()
        alert.messageText = "Dachsniff를 응용 프로그램 폴더로 옮길까요?"
        var lines = ["응용 프로그램 폴더에서 실행해야 새 버전이 나올 때 자동으로 업데이트됩니다."]
        if let installed {
            lines.append("설치된 \(installed)을 이 버전\(current.map { "(\($0))" } ?? "")으로 바꿉니다.")
        }
        if running != nil { lines.append("실행 중인 Dachsniff는 종료됩니다. 창 배치는 저장됩니다.") }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: "응용 프로그램 폴더로 옮기기")
        alert.addButton(withTitle: running == nil ? "옮기지 않고 실행" : "실행 중인 앱 쓰기")
        guard alert.runModal() == .alertFirstButtonReturn else {
            guard let running, let app = running.bundleURL else { return true }
            handOff(to: app, urls: openedURLs)
            return false
        }

        do {
            try InstallMover(source: source, destination: destination).moveAndRelaunch()
        } catch {
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = "응용 프로그램 폴더로 옮기지 못했습니다"
            failure.informativeText = "\(error.localizedDescription)\n\nFinder에서 Dachsniff를 응용 프로그램 폴더로 끌어 놓아 설치할 수 있습니다."
            failure.runModal()
            return true
        }
        NSApp.terminate(nil)
        return false
    }

    /// 다른 사본을 앞으로 가져오고(꺼져 있으면 열고) 열기 요청을 넘긴 뒤 종료한다.
    private static func handOff(to app: URL, urls: [URL]) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let quit: (NSRunningApplication?, Error?) -> Void = { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        if urls.isEmpty {
            NSWorkspace.shared.openApplication(at: app, configuration: configuration, completionHandler: quit)
        } else {
            NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: configuration, completionHandler: quit)
        }
    }
}

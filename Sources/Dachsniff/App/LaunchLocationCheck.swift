import AppKit
import DachsniffCore

/// 설치를 잘못한 채(DMG에서 바로, 다운로드 폴더에서, 격리된 사본으로) 실행하면 응용 프로그램 폴더로 옮기기를 권한다.
///
/// 그대로 두면 자동 업데이트가 안 되고, 이미 설치된 Dachsniff와 둘이 함께 떠서 같은 작업 공간·색인 파일을 쓴다.
/// 그래서 실행 중인 사본이 있으면 "옮기지 않고 실행" 대신 "실행 중인 앱 열기"를 준다. 개발용 빌드 폴더 등(`.other`)은 묻지 않는다.
enum LaunchLocationCheck {
    /// `applicationDidFinishLaunching` 맨 앞에서 부른다. 계속 실행하면 true. false면 앱이 곧 종료되니 아무것도 만들지 않는다.
    /// - Parameter openedURLs: 이 실행과 함께 온 열기 요청(Dock에 놓은 폴더 등). 다른 사본으로 넘길 때 함께 넘긴다.
    static func run(openedURLs: [URL]) -> Bool {
        guard !DebugSnapshot.isActive, Bundle.main.bundleIdentifier == AppIdentity.bundleID else { return true }
        let source = Bundle.main.bundleURL
        let origin = InstallMover.originalLocation(of: source)
        let destination = InstallMover.defaultDestination()
        let installed = FileManager.default.fileExists(atPath: destination.path) ? InstallMover.version(of: destination) : nil
        let current = InstallMover.version(of: source)
        let advice = InstallLocation.advice(
            bundlePath: source.path, originalPath: origin?.path, home: NSHomeDirectory(),
            isOnReadOnlyVolume: (try? source.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false,
            installed: installed, current: current)
        guard advice != .run else { return true }

        let running = InstallMover.otherInstances().first
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        switch advice {
        case .run:
            return true
        case .reopenInPlace:
            alert.messageText = "Dachsniff를 다시 열까요?"
            alert.informativeText = "macOS가 내려받은 앱을 임시 위치에서 실행했습니다. 자동 업데이트를 사용하려면 응용 프로그램 폴더에서 다시 열어야 합니다."
            alert.addButton(withTitle: "다시 열기")
        case .openInstalled:
            // 같은 버전이 이미 설치되어 있으면(설치한 뒤 DMG를 다시 연 경우) 그것을 연다. 받은 DMG가 자동 업데이트된
            // 설치보다 옛 버전이면 바꾸지 않는다.
            let isSame = installed == current
            let versions = (installed?.description ?? "", current?.description ?? "")
            alert.messageText = isSame ? "Dachsniff가 이미 설치되어 있습니다" : "설치된 Dachsniff의 버전이 더 높습니다"
            alert.informativeText = isSame
                ? "응용 프로그램 폴더에 같은 버전(\(versions.0))이 있습니다."
                : "설치된 버전 \(versions.0) · 지금 연 버전 \(versions.1)"
            alert.addButton(withTitle: running == nil ? "설치된 앱 열기" : "실행 중인 앱 열기")
        case .move:
            alert.messageText = "Dachsniff를 응용 프로그램 폴더로 옮길까요?"
            var lines = ["자동 업데이트를 사용하려면 응용 프로그램 폴더에 설치하세요."]
            if let installed {
                lines.append("기존 버전(\(installed))을 새 버전\(current.map { "(\($0))" } ?? "")으로 교체합니다.")
            }
            if running != nil { lines.append("창 배치를 저장한 뒤 실행 중인 Dachsniff를 종료합니다.") }
            alert.informativeText = lines.joined(separator: "\n")
            alert.addButton(withTitle: "응용 프로그램 폴더로 옮기기")
        }
        // 다른 사본이 실행 중이면 이 사본은 실행하지 않는다.
        switch (advice, running) {
        case (.openInstalled, nil): alert.addButton(withTitle: "이 버전 실행")
        case (.openInstalled, _): alert.addButton(withTitle: "종료")
        case (_, nil): alert.addButton(withTitle: advice == .move ? "옮기지 않고 실행" : "그대로 실행")
        case (_, _): alert.addButton(withTitle: "실행 중인 앱 열기")
        }
        let accepted = alert.runModal() == .alertFirstButtonReturn

        if advice == .openInstalled {
            if accepted {
                handOff(to: running?.bundleURL ?? destination, urls: openedURLs)
            } else if running == nil {
                return true
            } else {
                NSApp.terminate(nil)
            }
            return false
        }
        guard accepted else { return !handOffToRunning(urls: openedURLs) }
        do {
            if advice == .reopenInPlace, let origin {
                try InstallMover.reopenInPlace(origin)
            } else {
                try InstallMover(source: source, destination: destination).moveAndRelaunch()
            }
        } catch {
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = advice == .move ? "응용 프로그램 폴더로 옮기지 못했습니다" : "Dachsniff를 다시 열지 못했습니다"
            failure.informativeText = advice == .move
                ? "\(error.localizedDescription)\n\nFinder에서 Dachsniff를 응용 프로그램 폴더로 드래그하세요."
                : error.localizedDescription
            failure.runModal()
            return !handOffToRunning(urls: openedURLs)
        }
        NSApp.terminate(nil)
        return false
    }

    /// 다른 사본이 실행 중이면 그 앱을 열고 true. 둘이 같은 작업 공간·색인 파일을 쓰지 않게 한다.
    private static func handOffToRunning(urls: [URL]) -> Bool {
        guard let app = InstallMover.otherInstances().first?.bundleURL else { return false }
        handOff(to: app, urls: urls)
        return true
    }

    /// 다른 사본을 앞으로 가져오고(꺼져 있으면 열고) 열기 요청을 넘긴 뒤 종료한다.
    private static func handOff(to app: URL, urls: [URL]) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        // 기본값이면 번들 ID가 같은 이 프로세스를 연 것으로 끝나 아무 앱도 열리지 않을 수 있다.
        configuration.allowsRunningApplicationSubstitution = false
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

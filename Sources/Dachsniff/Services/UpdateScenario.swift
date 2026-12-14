import Foundation
import DachsniffCore

/// 개발용: 창 없이 이 앱 번들을 실제로 업데이트해 본다. `DACHSNIFF_UPDATE_FEED=<latest.json의 주소(file:// 가능)>`로 실행한다.
///
/// 내려받기·해시·서명·버전 확인과 번들 바꾸기를 실제 코드로 하고 결과를 표준 출력에 찍은 뒤 종료한다.
/// 받는 것은 배포용 서명이 맞는 더 새로운 버전뿐이라, 이 변수로 다른 앱을 설치할 수는 없다.
enum UpdateScenario {
    static func runIfRequested() {
        guard let feed = ProcessInfo.processInfo.environment["DACHSNIFF_UPDATE_FEED"].flatMap(URL.init(string:)) else { return }
        Task.detached {
            do {
                print(try await run(feed))
                exit(0)
            } catch {
                print("실패: \(error.localizedDescription)")
                exit(1)
            }
        }
        dispatchMain()
    }

    private static func run(_ feed: URL) async throws -> String {
        guard UpdateSignature.isRunningReleaseBuild, let current = UpdateEnvironment.currentVersion else { return "배포용으로 서명된 앱이 아님" }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("DachsniffUpdate-\(UUID().uuidString)", isDirectory: true)
        let installer = UpdateInstaller(target: Bundle.main.bundleURL, directory: directory)
        defer { installer.cleanUp() }
        let client = UpdateClient(feed: feed)
        let manifest = try await client.fetchManifest()
        switch manifest.availability(for: current, system: UpdateEnvironment.systemVersion) {
        case .upToDate, .newerInstalled: return "새 버전 없음(지금 \(current), 릴리스 \(manifest.version))"
        case .requiresSystem(let minimum): return "버전 \(manifest.version) 설치에 macOS \(minimum) 이상 필요"
        case .available: break
        }
        try installer.reset()
        try await client.download(manifest, to: installer.archive)
        try installer.install(try installer.prepare(manifest))
        return "설치함: \(current) → \(manifest.version)"
    }
}

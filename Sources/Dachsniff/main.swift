import AppKit
import DachsniffCore

// 개발용 측정 모드(DACHSNIFF_INDEX_BENCH). 요청되지 않았으면 바로 돌아온다.
SearchIndexBenchmark.runIfRequested()
// 개발용 업데이트 확인(DACHSNIFF_UPDATE_FEED).
UpdateScenario.runIfRequested()

// 번들 ID가 바뀐 뒤 첫 실행이면 옛 설정을 옮긴다. 설정을 읽는 것들(AppDelegate)보다 먼저 한다.
if !DebugSnapshot.isActive, Bundle.main.bundleIdentifier == AppIdentity.bundleID {
    BundleIDMigration(defaults: AppStorage.defaults, viewer: SystemFileViewerPreferences()).runIfNeeded()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(DebugSnapshot.isActive ? .accessory : .regular)
app.run()

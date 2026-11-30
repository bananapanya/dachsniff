import AppKit

// 개발용 측정 모드(FINDERPLUS_INDEX_BENCH). 요청되지 않았으면 바로 돌아온다.
SearchIndexBenchmark.runIfRequested()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(DebugSnapshot.isActive ? .accessory : .regular)
app.run()

import AppKit
import FinderPlusCore

/// 퀵서치 창의 개발용 스냅샷. `FINDERPLUS_SNAPSHOT_SCENARIO=quick-search`일 때 쓴다.
///
/// 탐색 창 대신 퀵서치 창만 띄운다. 색인은 `FINDERPLUS_START_PATH`(없으면 빈 임시 폴더)만 하므로
/// 실제 디스크를 읽지 않는다(`SearchIndexService`가 스냅샷 모드에서 보장한다).
/// `FINDERPLUS_SNAPSHOT_QUERY`(기본 "보고서")로 검색하고, 색인이 끝난 뒤 창 내용을 PNG로 저장하고 종료한다.
/// `FINDERPLUS_SNAPSHOT_SCROLL=end`면 찍기 전에 결과 끝까지 내려 다음 페이지를 불러오는지 본다.
///
/// 붙이는 곳: `AppDelegate`의 스냅샷 분기 맨 앞에서
/// `if QuickSearchSnapshot.isRequested { QuickSearchSnapshot.run(to: snapshotURL); return }`.
enum QuickSearchSnapshot {
    static let scenarioName = "quick-search"

    private static let environment = ProcessInfo.processInfo.environment
    /// 실행하는 동안 잡아 두는 객체.
    private static var retained: (SearchIndexService, QuickSearchWindowController)?

    static var isRequested: Bool {
        DebugSnapshot.isActive && environment["FINDERPLUS_SNAPSHOT_SCENARIO"] == scenarioName
    }

    private static var query: String {
        environment["FINDERPLUS_SNAPSHOT_QUERY"] ?? "보고서"
    }

    private static var delay: TimeInterval {
        environment["FINDERPLUS_SNAPSHOT_DELAY"].flatMap(TimeInterval.init) ?? 1.0
    }

    static func run(to url: URL) {
        NSApp.appearance = DebugSnapshot.appearance
        let service = SearchIndexService()
        let controller = QuickSearchWindowController(service: service)
        retained = (service, controller)
        service.start(after: 0)
        controller.show(query: query, activate: false)
        waitUntilReady(service, deadline: Date().addingTimeInterval(15)) {
            // 색인이 끝난 인덱스로 다시 찾은 뒤 찍는다.
            controller.show(query: query, activate: false)
            if environment["FINDERPLUS_SNAPSHOT_SCROLL"] == "end" {
                scrollToEnd(controller, times: 3)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                FileHandle.standardError.write(Data(describe(controller, service: service).utf8))
                guard let window = controller.window else { exit(1) }
                exit(write(window, to: url) ? 0 : 1)
            }
        }
    }

    /// 결과 끝으로 몇 번 내린다(내릴 때마다 다음 페이지가 붙어야 한다).
    private static func scrollToEnd(_ controller: QuickSearchWindowController, times: Int) {
        guard times > 0, let content = controller.contentViewController as? QuickSearchViewController else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let table = content.results.tableView
            table.scrollRowToVisible(table.numberOfRows - 1)
            table.displayIfNeeded()
            scrollToEnd(controller, times: times - 1)
        }
    }

    private static func waitUntilReady(_ service: SearchIndexService, deadline: Date, then action: @escaping () -> Void) {
        if service.status.state == .ready || Date() > deadline {
            action()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            waitUntilReady(service, deadline: deadline, then: action)
        }
    }

    private static func describe(_ controller: QuickSearchWindowController, service: SearchIndexService) -> String {
        let formatter = QuickSearchResultFormatter()
        var lines = [
            "퀵서치 루트: \(service.engine.configuration.roots.joined(separator: ", "))",
            "검색어: \(query)",
            "상태 줄: \(controller.statusSummary)",
            "표의 행 수: \(controller.resultHits.count)",
            "창 크기: \(Int(controller.window?.frame.width ?? 0))x\(Int(controller.window?.frame.height ?? 0))",
        ]
        for hit in controller.resultHits.prefix(20) {
            lines.append("  \(hit.name) | \(formatter.location(of: hit)) | \(formatter.size(of: hit)) | \(hit.match)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func write(_ window: NSWindow, to url: URL) -> Bool {
        guard let view = window.contentView else { return false }
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }
}

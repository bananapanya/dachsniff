import AppKit

/// 화면 없이 UI를 확인하기 위한 개발용 스냅샷.
/// `FINDERPLUS_SNAPSHOT=/tmp/out.png`로 실행하면 창 내용을 PNG로 저장하고 종료한다.
enum DebugSnapshot {
    private static let environment = ProcessInfo.processInfo.environment

    /// 스냅샷을 저장할 위치. nil이면 일반 실행.
    static var outputURL: URL? {
        environment["FINDERPLUS_SNAPSHOT"].map { URL(fileURLWithPath: $0) }
    }

    static var isActive: Bool { outputURL != nil }

    /// 시작 폴더 지정(스냅샷용).
    static var startURL: URL? {
        environment["FINDERPLUS_START_PATH"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private static var delay: TimeInterval {
        environment["FINDERPLUS_SNAPSHOT_DELAY"].flatMap(TimeInterval.init) ?? 1.5
    }

    /// 목록을 읽을 시간을 준 뒤 창을 찍고 종료한다.
    static func schedule(for window: NSWindow, to url: URL) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            exit(write(window, to: url) ? 0 : 1)
        }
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

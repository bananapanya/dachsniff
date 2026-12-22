import Foundation
import DachsniffCore

/// 폴더가 곧바로 답하는지 잰다. 메인 스레드에서 디스크를 읽는 AppKit 기능을 그 폴더에 써도 되는지 정하는 데 쓴다.
/// 꺼진 서버, 잠든 외장 디스크는 답하는 데 몇 초에서 1분이 걸린다.
enum FolderProbe {
    /// 메인 스레드가 답을 기다리는 한도.
    private static let waitLimit: TimeInterval = 0.1
    /// 한 번 읽는 데 이보다 오래 걸리면 느린 것으로 본다. AppKit은 폴더 하나에 열 번쯤 읽는다.
    private static let slowRead: TimeInterval = 0.015

    /// 읽는 데 걸린 시간. 답하지 않는 폴더에 다시 물어도 읽기를 더 쌓지 않는다.
    private static let reads = BackgroundValueCache<String, TimeInterval>(countLimit: 32) { path in
        let started = ProcessInfo.processInfo.systemUptime
        _ = try? URL(fileURLWithPath: path, isDirectory: true).resourceValues(forKeys: [.localizedNameKey])
        return ProcessInfo.processInfo.systemUptime - started
    }

    static func responds(_ url: URL) -> Bool {
        reads.refresh(url.path)
        guard reads.wait(for: [url.path], timeout: waitLimit), let elapsed = reads.value(for: url.path) else { return false }
        return elapsed < slowRead
    }
}

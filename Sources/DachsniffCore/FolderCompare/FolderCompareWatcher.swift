import Foundation

/// 비교한 두 폴더 안을 다른 앱이 바꾸는지 지켜본다. 이 앱의 파일 작업은 스스로 알리므로 받지 않는다.
///
/// - 파일이 생기거나 없어지거나 내용이 바뀐 것만 알린다. 비교하지 않는 태그, 권한 같은 속성의 변경과
///   macOS·NAS가 스스로 만드는 항목(`FolderCompareNames`)은 알리지 않는다. 다만 만들거나 고친 지 얼마 안 된 파일은 macOS가 그때의
///   표시를 뒤의 속성 변경에 합쳐 보내 가릴 수 없다. 놓치는 것보다 낫기 때문에 알린다.
/// - 네트워크 볼륨에서는 이 Mac이 바꾼 것만 알 수 있다.
/// - 해제되면 멈춘다.
public final class FolderCompareWatcher {
    private let streams: [FileEventStream]

    /// 돌아오면 이미 지켜보고 있다. 링크를 풀며 디스크를 읽으므로 백그라운드에서 부른다. 폴더가 없거나 시스템이 거부하면 nil.
    /// - Parameter onChange: `queue`에서 불린다. 경로는 그쪽 폴더에서의 상대 경로다. 무엇이 바뀌었는지 모르면 빈 문자열을 넘긴다.
    public init?(left: URL, right: URL, queue: DispatchQueue, onChange: @escaping (FolderCompareSide, [String]) -> Void) {
        guard let leftPath = FileSystemPrimitives.realPath(left), let rightPath = FileSystemPrimitives.realPath(right) else { return nil }
        // 시작하기 바로 전에 바뀐 것이 늦게 올 수 있다.
        let start = FileEventStream.currentEventID
        let filtering = DispatchQueue(label: "Dachsniff.FolderCompareWatcher", qos: .utility)
        let roots = BothSides(left: leftPath, right: rightPath)
        streams = FolderCompareSide.allCases.map { side in
            let root = roots[side]
            return FileEventStream(
                paths: [root], options: .init(latency: 1, ignoreSelf: true, watchRoot: false), queue: filtering
            ) { events in
                let paths = events.compactMap { $0.id > start ? Self.changedPath($0, in: root) : nil }
                if !paths.isEmpty { queue.async { onChange(side, paths) } }
            }
        }
        for stream in streams where !stream.start() { return nil }
    }

    /// 비교 결과가 달라질 수 있는 변경이면 `root`에서의 상대 경로.
    static func changedPath(_ event: FileEvent, in root: String) -> String? {
        if !event.flags.isDisjoint(with: .rescans) { return "" }
        guard !event.flags.isDisjoint(with: [.created, .removed, .renamed, .modified]) else { return nil }
        // 폴더째 옮기거나 지웠다.
        if event.path == root { return event.flags.isDisjoint(with: [.removed, .renamed]) ? nil : "" }
        let prefix = root == "/" ? root : root + "/"
        guard event.path.hasPrefix(prefix) else { return nil }
        let path = String(event.path.dropFirst(prefix.count))
        return FolderCompareNames.isSystemItem(path) ? nil : path
    }
}

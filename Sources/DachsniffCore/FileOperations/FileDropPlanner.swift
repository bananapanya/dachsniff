import Foundation

/// 끌어 놓기 한 번의 판정: 받지 않거나, 복사·이동한다.
public enum FileDropDecision: Equatable {
    /// 놓을 수 없다(커서에 금지 표시, 강조하지 않음).
    case refuse
    case transfer(TransferIntent)

    public var intent: TransferIntent? {
        if case .transfer(let intent) = self { return intent }
        return nil
    }
}

/// 파일을 폴더에 놓았을 때 무엇을 할지 정한다(Finder 규칙). 목록·탭·사이드바가 같이 쓴다.
///
/// - 같은 볼륨이면 이동, 다른 볼륨이면 복사. ⌥는 복사, ⌘는 이동으로 강제한다(`TransferIntent.forDrop`).
/// - 끌기를 시작한 쪽이 이동을 허락하지 않으면(다른 앱이 복사만 허락하는 경우) 복사한다.
/// - 폴더를 그 자신이나 그 하위 폴더에 놓을 수 없다.
/// - 이미 그 폴더에 있는 항목을 같은 폴더로 이동하는 것은 아무 일도 아니므로 받지 않는다
///   (목록 안에서 끌다가 놓아도 아무 일이 없게). 복사는 받는다(Finder처럼 "복사본"을 만든다).
public enum FileDropPlanner {
    public static func decide(
        sources: [URL],
        into folder: URL,
        optionKey: Bool = false,
        commandKey: Bool = false,
        sourceAllowsMove: Bool = true
    ) -> FileDropDecision {
        guard !sources.isEmpty, isFolder(folder) else { return .refuse }
        // 끄는 동안 메인 스레드에서 수만 개를 판정한다. 폴더 쪽은 한 번만 읽고 원본은 하나씩만 읽는다.
        let target = FileItemIdentity(folder)
        let lineage = FileSystemPrimitives.lineage(of: folder)
        for source in sources {
            guard let info = FileSystemPrimitives.lstatInfo(source) else { continue }
            let identity = FileItemIdentity(info)
            if identity == target || (info.st_mode & S_IFMT == S_IFDIR && lineage.contains(identity)) { return .refuse }
        }

        var intent = TransferIntent.forDrop(sources: sources, into: folder, optionKey: optionKey, commandKey: commandKey)
        if intent == .move, !sourceAllowsMove {
            intent = .copy
        }
        if intent == .move, uniqueParentFolders(of: sources).allSatisfy({ FileSystemPrimitives.sameItem($0, folder) }) {
            return .refuse
        }
        return .transfer(intent)
    }

    /// 폴더를 가리키는 심볼릭 링크(`/tmp` 등)도 폴더로 본다. 놓으면 링크가 가리키는 폴더에 들어간다.
    private static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

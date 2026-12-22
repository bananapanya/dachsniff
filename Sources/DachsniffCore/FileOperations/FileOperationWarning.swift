import Foundation

/// 대치 확인의 "나머지 모두"와 별도로, 이 대상에 대해서만 한 번 묻는다.
public enum FileOperationWarning: Equatable {
    case permanentDeletion(URL)
    /// 대치하기로 미리 고른 항목들이 휴지통이 없는 위치에 있다. 작업 하나에서 한 번만 묻는다.
    case permanentReplacement([URL])
    /// 휴지통으로 보내려던 항목이 휴지통이 없는 위치에 있다. 작업 하나에서 한 번만 묻는다.
    case deletionWithoutTrash([URL])
    case insufficientSpace(folder: URL, required: Int64, available: Int64)

    public var title: String {
        switch self {
        case .permanentDeletion(let url):
            return "“\(url.lastPathComponent)” 항목을 영구 삭제하고 대치할까요?"
        case .permanentReplacement(let urls):
            return urls.count == 1 ? FileOperationWarning.permanentDeletion(urls[0]).title : "기존 항목 \(urls.count)개를 영구 삭제하고 대치할까요?"
        case .deletionWithoutTrash(let urls):
            return urls.count == 1 ? "“\(urls[0].lastPathComponent)” 항목을 영구 삭제할까요?" : "\(urls.count)개 항목을 영구 삭제할까요?"
        case .insufficientSpace:
            return "대상 디스크의 여유 공간이 부족할 수 있습니다."
        }
    }

    public var details: String {
        switch self {
        case .permanentDeletion(let url):
            return "이 위치에서는 휴지통을 사용할 수 없습니다. 기존 항목과 그 안의 내용이 영구 삭제되며 복원할 수 없습니다.\n\n\(url.path)"
        case .deletionWithoutTrash(let urls):
            return "이 위치에서는 휴지통을 사용할 수 없습니다. 영구 삭제한 항목은 복원할 수 없습니다.\n\n" + Self.list(urls)
        case .permanentReplacement(let urls):
            return "이 위치에서는 휴지통을 사용할 수 없습니다. 대치되는 기존 항목이 영구 삭제되며 복원할 수 없습니다.\n\n" + Self.list(urls)
        case .insufficientSpace(let folder, let required, let available):
            func size(_ bytes: Int64) -> String {
                ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
            return """
            \(folder.path)
            예상 필요 공간 \(size(required))
            사용 가능 공간 \(size(available))
            부족한 공간 \(size(required - available))

            원본 크기를 기준으로 계산했습니다. 실제 사용량은 복제 방식이나 압축률에 따라 달라질 수 있습니다.
            """
        }
    }

    private static func list(_ urls: [URL]) -> String {
        let shown = urls.prefix(5).map(\.path).joined(separator: "\n")
        return urls.count > 5 ? "\(shown)\n외 \(urls.count - 5)개" : shown
    }
}

public typealias FileOperationConfirmation = (FileOperationWarning, @escaping (Bool) -> Void) -> Void

import Foundation
import FinderPlusCore

/// 목록 셀에 표시할 문자열 변환.
struct FileItemFormatter {
    private static let placeholder = "--"

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    func modified(_ item: FileItem) -> String {
        guard let date = item.modifiedAt else { return Self.placeholder }
        return dateFormatter.string(from: date)
    }

    func size(_ item: FileItem) -> String {
        guard let size = item.size else { return Self.placeholder }
        return sizeFormatter.string(fromByteCount: size)
    }

    func kind(_ item: FileItem) -> String {
        item.kind ?? ""
    }
}

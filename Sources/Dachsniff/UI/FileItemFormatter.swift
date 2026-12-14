import Foundation
import DachsniffCore

/// 목록 셀에 표시할 문자열 변환.
struct FileItemFormatter {
    private static let placeholder = "--"

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private let compactDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        return formatter
    }()

    private let monthDay: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return formatter
    }()

    private let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    func text(for column: ListColumn, _ item: FileItem) -> String {
        switch column {
        case .name: return item.name
        case .modified: return modified(item)
        case .created: return created(item)
        case .size: return size(item)
        case .kind: return kind(item)
        }
    }

    func modified(_ item: FileItem) -> String {
        guard let date = item.modifiedAt else { return Self.placeholder }
        return dateFormatter.string(from: date)
    }

    func created(_ item: FileItem) -> String {
        guard let date = item.createdAt else { return Self.placeholder }
        return dateFormatter.string(from: date)
    }

    func dateLabels(for date: Date?) -> [String] {
        guard let date else { return [Self.placeholder] }
        return [dateFormatter, compactDate, monthDay].map { $0.string(from: date) }
    }

    func size(_ item: FileItem) -> String {
        guard let size = item.size else { return Self.placeholder }
        return sizeFormatter.string(fromByteCount: size)
    }

    func kind(_ item: FileItem) -> String {
        item.kind ?? ""
    }
}

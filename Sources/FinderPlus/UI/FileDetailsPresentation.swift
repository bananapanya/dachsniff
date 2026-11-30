import AppKit
import ImageIO
import UniformTypeIdentifiers
import FinderPlusCore

/// 미리보기 컬럼·미리보기 패널에 보여 줄 항목 정보.
struct FileDetails {
    let info: FileInfo
    /// 그림 파일의 픽셀 크기. 그림이 아니거나 머리글을 읽지 못하면 nil.
    let pixelSize: CGSize?
}

/// `FileDetails`를 백그라운드에서 읽는다.
enum FileDetailsLoader {
    private static let queue = DispatchQueue(label: "local.finderplus.file-details", qos: .userInitiated, attributes: .concurrent)

    /// `completion`은 메인 스레드에서 불린다. 항목을 읽을 수 없으면 nil.
    static func load(_ url: URL, completion: @escaping (FileDetails?) -> Void) {
        queue.async {
            let info = try? FileInfoLoader().load(url)
            let details = info.map { FileDetails(info: $0, pixelSize: $0.isDirectory ? nil : pixelSize(of: url)) }
            DispatchQueue.main.async { completion(details) }
        }
    }

    /// 여러 항목의 요약. `completion`은 메인 스레드에서 불린다.
    static func loadSummary(_ urls: [URL], completion: @escaping (FileInfoSummary) -> Void) {
        queue.async {
            let summary = FileInfoLoader().summary(for: urls)
            DispatchQueue.main.async { completion(summary) }
        }
    }

    /// 그림 머리글만 읽어 픽셀 크기를 얻는다(이미지 전체를 풀지 않으므로 싸다).
    private static func pixelSize(of url: URL) -> CGSize? {
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// 정보 표시용 문자열.
struct FileDetailsFormatter {
    struct Row: Equatable {
        let title: String
        let value: String
    }

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    private let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    func size(_ bytes: Int64) -> String {
        sizeFormatter.string(fromByteCount: bytes)
    }

    /// 이름 아래 한 줄: "종류 - 크기". 폴더는 크기를 모르면 종류만.
    func subtitle(_ info: FileInfo) -> String {
        guard let size = info.size else { return info.kind }
        return info.kind.isEmpty ? self.size(size) : "\(info.kind) - \(self.size(size))"
    }

    /// "정보" 구역의 줄들. 값이 없는 줄은 뺀다.
    func rows(_ details: FileDetails) -> [Row] {
        let info = details.info
        var rows: [Row] = []
        func add(_ title: String, _ date: Date?) {
            if let date { rows.append(Row(title: title, value: dateFormatter.string(from: date))) }
        }
        add("생성일", info.createdAt)
        add("수정일", info.modifiedAt)
        add("최근 사용일", info.lastOpenedAt)
        if let pixels = details.pixelSize {
            rows.append(Row(title: "크기", value: "\(Int(pixels.width)) × \(Int(pixels.height))"))
        }
        if let source = info.whereFroms.first(where: { !$0.isEmpty }) {
            rows.append(Row(title: "다운로드 위치", value: Self.host(of: source)))
        }
        return rows
    }

    /// 주소면 호스트만, 아니면 그대로(Finder도 도메인만 보여 준다).
    private static func host(of source: String) -> String {
        URL(string: source)?.host ?? source
    }
}

/// "정보" 구역: 오른쪽 정렬한 제목과 왼쪽 정렬한 값의 두 칸 격자.
enum FileDetailsGrid {
    static func make(_ rows: [FileDetailsFormatter.Row], fontSize: CGFloat = NSFont.smallSystemFontSize) -> NSGridView {
        let views = rows.map { row -> [NSView] in
            let title = NSTextField(labelWithString: row.title)
            title.font = .systemFont(ofSize: fontSize)
            title.textColor = .secondaryLabelColor
            title.alignment = .right
            let value = NSTextField(labelWithString: row.value)
            value.font = .systemFont(ofSize: fontSize)
            value.lineBreakMode = .byTruncatingMiddle
            value.isSelectable = true
            // 격자가 내용 너비를 지키려는 힘(hugging)보다는 강하고, 칸 너비 상한(필수)보다는 약하다.
            value.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(751), for: .horizontal)
            return [title, value]
        }
        let grid = NSGridView(views: views)
        grid.rowSpacing = 4
        grid.columnSpacing = 8
        if grid.numberOfColumns == 2 {
            grid.column(at: 0).xPlacement = .trailing
            grid.column(at: 1).xPlacement = .leading
        }
        grid.setContentHuggingPriority(.defaultHigh, for: .vertical)
        // 남는 너비를 받아 늘어나면 칸 정렬이 흐트러지므로 내용 너비를 지키고 앞쪽에 붙는다.
        grid.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        return grid
    }
}

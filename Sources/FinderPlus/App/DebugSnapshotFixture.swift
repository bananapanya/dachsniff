import AppKit

/// 스냅샷용 임시 폴더 트리. 여러 단계 폴더, 직접 그린 그림, 글 파일, 한글 이름을 만든다.
/// 사용자 파일은 건드리지 않고 임시 디렉터리 안에만 만든다.
struct DebugSnapshotFixture {
    let root: URL

    var documents: URL { root.appendingPathComponent("문서", isDirectory: true) }
    var project: URL { documents.appendingPathComponent("프로젝트 A", isDirectory: true) }
    var design: URL { project.appendingPathComponent("디자인", isDirectory: true) }
    var cover: URL { design.appendingPathComponent("표지 시안.png") }
    var minutes: URL { project.appendingPathComponent("회의록.txt") }

    static func make() throws -> DebugSnapshotFixture {
        let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        let root = base.appendingPathComponent("finderplus-stage5-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let fixture = DebugSnapshotFixture(root: root)
        try fixture.build()
        return fixture
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    private func build() throws {
        for folder in ["Desktop", "Developer", "Documents", "Downloads", "사진", "음악", ".숨김 폴더"] {
            try makeFolder(root.appendingPathComponent(folder, isDirectory: true))
        }
        try makeFolder(design)
        try makeFolder(project.appendingPathComponent("자료", isDirectory: true))
        try makeFolder(documents.appendingPathComponent("보관함", isDirectory: true))

        try text("이 폴더는 FinderPlus 스냅샷용입니다.\n", at: root.appendingPathComponent("읽어보기.md"))
        try text("항목,금액\n장비,1200000\n출장,350000\n", at: documents.appendingPathComponent("예산.csv"))
        try text("2026년 보고서 초안\n\n1. 개요\n2. 일정\n", at: documents.appendingPathComponent("연간 보고서.txt"))
        try text("회의록\n\n- 컬럼 보기 검토\n- 미리보기 패널 검토\n- 다음 회의: 12월 3일\n", at: minutes)
        try text("{ \"name\": \"프로젝트 A\" }\n", at: project.appendingPathComponent("설정.json"))
        try text("아이콘 메모\n", at: design.appendingPathComponent("메모.txt"))

        try image(at: cover, size: NSSize(width: 1600, height: 1000), colors: (.systemIndigo, .systemTeal), label: "표지 시안")
        try image(at: design.appendingPathComponent("아이콘.png"), size: NSSize(width: 512, height: 512),
                  colors: (.systemOrange, .systemPink), label: "A")
        try image(at: design.appendingPathComponent("배경.png"), size: NSSize(width: 1920, height: 1080),
                  colors: (.systemGreen, .systemBlue), label: "배경")
        for (index, name) in ["바다", "산", "도시"].enumerated() {
            try image(at: root.appendingPathComponent("사진/\(name).png"), size: NSSize(width: 800, height: 600),
                      colors: (index == 0 ? .systemBlue : .systemBrown, .systemYellow), label: name)
        }
        setWhereFrom(["https://example.com/assets/cover.png", "https://example.com/assets/"], at: cover)
    }

    private func makeFolder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func text(_ contents: String, at url: URL) throws {
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }

    /// 두 색의 사선 그라데이션 위에 글자를 얹은 PNG.
    private func image(at url: URL, size: NSSize, colors: (NSColor, NSColor), label: String) throws {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSGradient(starting: colors.0, ending: colors.1)?.draw(in: NSRect(origin: .zero, size: size), angle: 35)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: size.height / 5),
            .foregroundColor: NSColor.white,
        ]
        let text = label as NSString
        let textSize = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2),
                  withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// "다운로드 위치" 표시를 확인하기 위한 kMDItemWhereFroms(이진 plist).
    private func setWhereFrom(_ sources: [String], at url: URL) {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: sources, format: .binary, options: 0) else {
            return
        }
        _ = data.withUnsafeBytes { buffer in
            setxattr(url.path, "com.apple.metadata:kMDItemWhereFroms", buffer.baseAddress, buffer.count, 0, 0)
        }
    }
}

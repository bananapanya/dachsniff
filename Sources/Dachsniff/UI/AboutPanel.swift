import AppKit

/// "Dachsniff에 관하여". 시스템 표준 창(아이콘·버전·저작권)에 한 줄 소개와 웹·GitHub·후원 링크를 더한다.
enum AboutPanel {
    static let links: [(title: String, url: URL)] = [
        ("웹사이트", URL(string: "https://bananapanya.com/apps/dachsniff/")!),
        ("GitHub", URL(string: "https://github.com/bananapanya/dachsniff")!),
        ("후원하기", URL(string: "https://github.com/sponsors/splatoon-git")!),
    ]

    static func show() {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    private static var credits: NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 6
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let text = NSMutableAttributedString(string: "탭과 화면 분할을 지원하는 macOS 파일 관리자\n", attributes: attributes)
        for (index, link) in links.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "  ·  ", attributes: attributes)) }
            text.append(NSAttributedString(string: link.title, attributes: attributes.merging([.link: link.url]) { $1 }))
        }
        return text
    }
}

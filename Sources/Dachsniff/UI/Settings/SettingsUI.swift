import AppKit

/// 설정 탭들이 함께 쓰는 작은 도우미.
enum SettingsUI {
    static let contentWidth: CGFloat = 464
    static let sectionInset: CGFloat = 14
    static var sectionWidth: CGFloat { contentWidth - sectionInset * 2 }

    static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        return label
    }

    /// 관련된 항목은 구분선을 긋지 않고 한 바탕에 모은다.
    static func section(_ views: [NSView], spacing: CGFloat = 12, width: CGFloat = contentWidth) -> NSStackView {
        let stack = SettingsSection(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.edgeInsets = NSEdgeInsets(top: sectionInset, left: sectionInset, bottom: sectionInset, right: sectionInset)
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        return stack
    }

    static func row(_ title: NSView, trailing: NSView) -> NSStackView {
        let row = NSStackView(views: [title])
        row.addView(trailing, in: .trailing)
        row.widthAnchor.constraint(equalToConstant: sectionWidth).isActive = true
        return row
    }

    /// 보조 설명용 작은 회색 글자. 여러 줄로 줄바꿈한다.
    static func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 460
        return label
    }

    /// 안쪽 여백을 두고 내용을 고정 너비로 감싼 뷰.
    static func container(_ content: NSView, width: CGFloat) -> NSView {
        let view = SettingsBackground()
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: width),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            content.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -28),
            content.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -24),
        ])
        return view
    }

    /// 번들 ID로 앱 이름을 찾는다. 설치되어 있지 않으면 번들 ID를 그대로 돌려준다.
    static func appName(forBundleID bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return appDisplayName(url)
    }

    /// 앱 번들의 표시 이름(".app" 뺌). 디스크 읽기라 잠깐만 기다리고, 늦으면 파일 이름을 쓴다.
    static func appDisplayName(_ url: URL) -> String {
        MetadataLookup.names.value(forPath: url.path) { url.lastPathComponent }
            .replacingOccurrences(of: ".app", with: "")
    }

    static func showError(_ error: Error, in window: NSWindow?) {
        let alert = NSAlert(error: error)
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}

private final class SettingsBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        Theme.surface.setFill()
        dirtyRect.fill()
    }
}

private final class SettingsSection: NSStackView {
    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let color = dark ? NSColor.white.withAlphaComponent(0.06) : Theme.field.withAlphaComponent(0.78)
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()
    }
}

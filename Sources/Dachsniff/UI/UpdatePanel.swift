import AppKit

/// 확인을 누르면 곧바로 나타나고 결과까지 같은 창을 쓴다. 닫아도 백그라운드 작업은 계속된다.
final class UpdatePanel: NSObject {
    let window = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let title = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let dismiss = NSButton(title: "닫기", target: nil, action: nil)
    private let download = NSButton(title: "다운로드 페이지 열기", target: nil, action: nil)
    private let retry = NSButton(title: "다시 시도", target: nil, action: nil)
    private let install = NSButton(title: "지금 설치하고 다시 열기", target: nil, action: nil)
    private let onRetry: () -> Void
    private let onInstall: () -> Void

    init(onRetry: @escaping () -> Void, onInstall: @escaping () -> Void) {
        self.onRetry = onRetry
        self.onInstall = onInstall
        super.init()
        window.title = "Dachsniff 업데이트"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.font = .boldSystemFont(ofSize: 15)
        detail.textColor = .secondaryLabelColor
        detail.isSelectable = true
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.sizeToFit()
        let heading = NSStackView(views: [spinner, title])
        heading.alignment = .centerY
        let labels = NSStackView(views: [heading, detail])
        labels.orientation = .vertical
        labels.alignment = .leading
        let info = NSStackView(views: [icon, labels])
        info.alignment = .top
        info.spacing = 16
        let buttons = NSStackView(views: [NSView(), dismiss, download, retry, install])
        let content = NSStackView(views: [info, buttons])
        content.orientation = .vertical
        content.alignment = .trailing
        content.spacing = 22
        let root = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            buttons.widthAnchor.constraint(equalTo: info.widthAnchor),
            icon.widthAnchor.constraint(equalToConstant: 64),
            icon.heightAnchor.constraint(equalToConstant: 64),
            detail.widthAnchor.constraint(equalToConstant: 326),
            title.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
        ])
        detail.preferredMaxLayoutWidth = 326
        title.preferredMaxLayoutWidth = 300
        window.contentView = root
        for button in [dismiss, download, retry, install] {
            button.target = self
            button.action = #selector(clicked(_:))
            button.bezelStyle = .rounded
        }
        dismiss.keyEquivalent = "\u{1b}"
        install.bezelColor = .controlAccentColor
        retry.bezelColor = .controlAccentColor
    }

    private var centered = false
    func show(takingFocus: Bool) {
        if !centered {
            window.center()
            centered = true
        }
        if takingFocus { window.makeKeyAndOrderFront(nil) } else { window.orderFront(nil) }
    }

    func update(_ service: UpdateService) {
        title.stringValue = service.panelTitle
        detail.stringValue = service.panelDetail
        spinner.isHidden = !service.state.isWorking
        if service.state.isWorking { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        dismiss.title = service.state.isWorking ? "백그라운드에서 계속" : "닫기"
        download.isHidden = true
        retry.isHidden = true
        install.isHidden = true
        switch service.state {
        case .ready:
            install.isHidden = false
            dismiss.title = service.isAutomatic ? "종료할 때 설치" : "나중에"
        case .manual: download.isHidden = false
        case .failed:
            download.isHidden = false
            retry.isHidden = false
        default: break
        }
        if let view = window.contentView {
            window.setContentSize(view.fittingSize)
        }
    }

    @objc private func clicked(_ sender: NSButton) {
        switch sender {
        case install: onInstall()
        case retry: onRetry()
        case download: NSWorkspace.shared.open(UpdateClient.downloadPage)
        default: window.orderOut(nil)
        }
    }
}

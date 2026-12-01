import AppKit
import DachsniffCore

/// "모양" 탭: 외관(시스템·라이트·다크)과 테마 견본. 고르면 열린 창이 모두 바로 바뀐다.
/// 보기 메뉴의 "테마"·"모양"으로 바꿔도 이 탭이 따라간다(`ThemeManager.didChangeNotification`).
final class AppearanceSettingsViewController: NSViewController {
    private let appearance: AppearanceSettingsControlling
    private let modeControl = NSSegmentedControl(
        labels: AppearanceMode.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let cards = ThemeID.allCases.map(ThemeSwatchCard.init(themeID:))
    private var observation: NotificationObservation?

    init(appearance: AppearanceSettingsControlling) {
        self.appearance = appearance
        super.init(nibName: nil, bundle: nil)
        title = "모양"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 뷰 구성

    override func loadView() {
        modeControl.target = self
        modeControl.action = #selector(modeChanged(_:))
        modeControl.setAccessibilityLabel("모양")
        for card in cards {
            card.target = self
            card.action = #selector(themeChosen(_:))
        }

        let modeRow = NSStackView(views: [NSTextField(labelWithString: "모양:"), modeControl])
        modeRow.spacing = 10
        let modeNote = SettingsUI.note("시스템을 고르면 macOS의 라이트·다크 설정을 따릅니다.")

        let grid = NSStackView()
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 8
        let columns = 4
        for start in stride(from: 0, to: cards.count, by: columns) {
            let row = NSStackView(views: Array(cards[start..<min(start + columns, cards.count)]))
            row.spacing = 12
            grid.addArrangedSubview(row)
        }
        grid.setAccessibilityElement(true)
        grid.setAccessibilityRole(.radioGroup)
        grid.setAccessibilityLabel("테마")

        let stack = NSStackView(views: [modeRow, modeNote, NSTextField(labelWithString: "테마"), grid])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(20, after: modeNote)

        view = SettingsUI.container(stack, width: 520)
        preferredContentSize = view.fittingSize
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        refresh()
        observation = NotificationObservation(name: ThemeManager.didChangeNotification, object: nil) { [weak self] in
            self?.refresh()
        }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        observation = nil
    }

    // MARK: - 표시와 동작

    private func refresh() {
        modeControl.selectedSegment = AppearanceMode.allCases.firstIndex(of: appearance.appearanceMode) ?? 0
        for card in cards {
            card.isChosen = card.themeID == appearance.themeID
            // 외관을 바꾸면 견본도 라이트·다크로 다시 그린다.
            card.needsDisplay = true
        }
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        guard AppearanceMode.allCases.indices.contains(sender.selectedSegment) else { return }
        appearance.appearanceMode = AppearanceMode.allCases[sender.selectedSegment]
        refresh()
    }

    @objc private func themeChosen(_ sender: ThemeSwatchCard) {
        appearance.themeID = sender.themeID
        refresh()
    }
}

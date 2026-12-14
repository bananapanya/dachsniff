import AppKit
import DachsniffCore

/// 보기 메뉴에서 외관·재질·테마를 바꾸어도 선택 상태와 견본을 함께 갱신한다.
final class AppearanceSettingsViewController: NSViewController {
    private let appearance: AppearanceSettingsControlling
    private let modeControl = NSSegmentedControl(
        labels: AppearanceMode.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let materialControl = NSSegmentedControl(
        labels: ThemeMaterial.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let materialNote = SettingsUI.note("")
    private lazy var glass = GlassSettingsControls(appearance: appearance)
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
        materialControl.target = self
        materialControl.action = #selector(materialChanged(_:))
        for card in cards {
            card.target = self
            card.action = #selector(themeChosen(_:))
        }

        let modes = SettingsUI.section([
            row("모양", symbol: "circle.lefthalf.filled", control: modeControl),
            row("재질", symbol: "square.3.layers.3d", control: materialControl),
        ])
        let heading = SettingsUI.heading("테마")
        let glassSection = glass.makeSection()
        let stack = NSStackView(views: [modes, materialNote, glassSection, heading, themeGrid()])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(14, after: materialNote)
        stack.setCustomSpacing(18, after: glassSection)

        view = SettingsUI.container(stack, width: 520)
        refresh()
        preferredContentSize = view.fittingSize
    }

    private func row(_ title: String, symbol: String, control: NSSegmentedControl) -> NSView {
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        icon.setAccessibilityElement(false)
        icon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        control.segmentDistribution = .fillEqually
        control.widthAnchor.constraint(equalToConstant: 294).isActive = true
        control.setAccessibilityLabel(title)

        let label = NSStackView(views: [icon, NSTextField(labelWithString: title)])
        return SettingsUI.row(label, trailing: control)
    }

    private func themeGrid() -> NSView {
        let grid = NSStackView()
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 8
        let columns = 4
        for start in stride(from: 0, to: cards.count, by: columns) {
            let row = NSStackView(views: Array(cards[start..<min(start + columns, cards.count)]))
            row.spacing = 8
            grid.addArrangedSubview(row)
        }
        grid.setAccessibilityElement(true)
        grid.setAccessibilityRole(.radioGroup)
        grid.setAccessibilityLabel("테마")
        return grid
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
        materialControl.selectedSegment = ThemeMaterial.allCases.firstIndex(of: appearance.material) ?? 0
        materialNote.stringValue = materialDescription
        glass.refresh()
        for card in cards {
            card.isChosen = card.themeID == appearance.themeID
        }
    }

    private var materialDescription: String {
        let liquid = appearance.material.usesLiquid(for: appearance.themeID, reduceTransparency: false)
        let systemSidebar = appearance.material == .automatic && appearance.themeID == .system
        if (liquid || systemSidebar) && NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            return "macOS에서 ‘투명도 감소’가 켜져 있어 불투명하게 표시됩니다."
        }
        if liquid {
            if #available(macOS 26, *) {
                return "탭, 도구 막대, 사이드바, 빠른 검색 창에 적용됩니다."
            }
            return "이 버전의 macOS에서는 반투명한 흐림 효과를 사용합니다."
        }
        if appearance.material == .automatic {
            return "테마의 기본 재질을 사용합니다. 유리 효과를 조절하려면 리퀴드 글라스를 선택하세요."
        }
        return "테마의 바탕색을 사용합니다. 유리 효과를 조절하려면 리퀴드 글라스를 선택하세요."
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        guard AppearanceMode.allCases.indices.contains(sender.selectedSegment) else { return }
        appearance.appearanceMode = AppearanceMode.allCases[sender.selectedSegment]
        refresh()
    }

    @objc private func materialChanged(_ sender: NSSegmentedControl) {
        guard ThemeMaterial.allCases.indices.contains(sender.selectedSegment) else { return }
        appearance.material = ThemeMaterial.allCases[sender.selectedSegment]
        refresh()
    }

    @objc private func themeChosen(_ sender: ThemeSwatchCard) {
        appearance.themeID = sender.themeID
        refresh()
    }
}

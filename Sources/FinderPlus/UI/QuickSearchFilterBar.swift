import AppKit
import FinderPlusCore

/// 퀵서치의 종류(전체 / 파일 / 폴더)와 정렬(관련도 / 이름 / 수정일 / 크기) 줄.
/// 선택한 정렬을 다시 누르면 방향이 바뀐다(관련도 제외).
final class QuickSearchFilterBar: NSView {
    var onChange: (() -> Void)?

    private(set) var kind: SearchQuery.ItemKind = .any
    private(set) var sort: SearchQuery.Sort = .relevance

    private let kindControl = NSSegmentedControl(labels: ["전체", "파일", "폴더"], trackingMode: .selectOne, target: nil, action: nil)
    private let sortControl = NSSegmentedControl(labels: ["관련도", "이름", "수정일", "크기"], trackingMode: .selectOne, target: nil, action: nil)
    private static let sortTitles = ["관련도", "이름", "수정일", "크기"]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - 구성

    private func setUp() {
        for control in [kindControl, sortControl] {
            control.controlSize = .small
            control.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            control.target = self
            control.segmentStyle = .rounded
        }
        kindControl.selectedSegment = 0
        kindControl.action = #selector(kindChanged(_:))
        sortControl.selectedSegment = 0
        sortControl.action = #selector(sortChanged(_:))
        sortControl.toolTip = "선택한 정렬을 다시 누르면 순서가 바뀝니다."

        let sortLabel = NSTextField(labelWithString: "정렬")
        sortLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        sortLabel.textColor = .secondaryLabelColor
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)

        let stack = NSStackView(views: [kindControl, spacer, sortLabel, sortControl])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 2, left: 12, bottom: 6, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        updateSortLabels()
    }

    // MARK: - 액션

    @objc private func kindChanged(_ sender: NSSegmentedControl) {
        let kinds: [SearchQuery.ItemKind] = [.any, .filesOnly, .foldersOnly]
        kind = kinds[max(0, min(sender.selectedSegment, kinds.count - 1))]
        onChange?()
    }

    @objc private func sortChanged(_ sender: NSSegmentedControl) {
        let segment = sender.selectedSegment
        if segment == Self.segment(for: sort) {
            sort = Self.flipped(sort)
        } else {
            sort = Self.defaultSort(forSegment: segment)
        }
        updateSortLabels()
        onChange?()
    }

    private func updateSortLabels() {
        let selected = Self.segment(for: sort)
        for (segment, title) in Self.sortTitles.enumerated() {
            var label = title
            if segment == selected, let ascending = Self.isAscending(sort) {
                label += ascending ? " ↑" : " ↓"
            }
            sortControl.setLabel(label, forSegment: segment)
        }
    }

    // MARK: - 정렬 값

    /// 처음 고를 때의 방향: 이름은 오름차순, 날짜·크기는 큰 것(최신)부터.
    private static func defaultSort(forSegment segment: Int) -> SearchQuery.Sort {
        switch segment {
        case 1: return .name(ascending: true)
        case 2: return .modificationDate(ascending: false)
        case 3: return .size(ascending: false)
        default: return .relevance
        }
    }

    private static func segment(for sort: SearchQuery.Sort) -> Int {
        switch sort {
        case .relevance: return 0
        case .name: return 1
        case .modificationDate: return 2
        case .size: return 3
        }
    }

    private static func isAscending(_ sort: SearchQuery.Sort) -> Bool? {
        switch sort {
        case .relevance: return nil
        case .name(let ascending), .modificationDate(let ascending), .size(let ascending): return ascending
        }
    }

    private static func flipped(_ sort: SearchQuery.Sort) -> SearchQuery.Sort {
        switch sort {
        case .relevance: return .relevance
        case .name(let ascending): return .name(ascending: !ascending)
        case .modificationDate(let ascending): return .modificationDate(ascending: !ascending)
        case .size(let ascending): return .size(ascending: !ascending)
        }
    }
}

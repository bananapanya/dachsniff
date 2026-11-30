import Foundation
import Testing
@testable import FinderPlusCore

/// `#require(layout.splitPane(...))`처럼 매크로 안에서 mutating 메서드를 부르면
/// 매크로가 값의 복사본에 호출하려 해 컴파일되지 않는다. 그래서 바깥에서 부르고 결과만 검사한다.
extension PaneLayout {
    mutating func requireSplit(
        _ paneID: UUID,
        axis: SplitAxis,
        placement: PanePlacement = .after,
        url: URL,
        activate: Bool = true,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> UUID {
        let id = splitPane(paneID, axis: axis, placement: placement, url: url, activate: activate)
        return try #require(id, sourceLocation: sourceLocation)
    }

    mutating func requireSplit(
        _ paneID: UUID,
        axis: SplitAxis,
        placement: PanePlacement = .after,
        movingTab tabID: UUID,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> UUID {
        let id = splitPane(paneID, axis: axis, placement: placement, movingTab: tabID)
        return try #require(id, sourceLocation: sourceLocation)
    }

    mutating func requireTab(
        url: URL,
        toPane paneID: UUID? = nil,
        selecting: Bool = true,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> UUID {
        let id = addTab(url: url, toPane: paneID, selecting: selecting)
        return try #require(id, sourceLocation: sourceLocation)
    }
}

/// 분할 트리 테스트에서 함께 쓰는 폴더 URL과 비교 도우미.
enum PaneFixture {
    static let a = URL(fileURLWithPath: "/a", isDirectory: true)
    static let b = URL(fileURLWithPath: "/b", isDirectory: true)
    static let c = URL(fileURLWithPath: "/c", isDirectory: true)
    static let d = URL(fileURLWithPath: "/d", isDirectory: true)
    static let home = URL(fileURLWithPath: "/home", isDirectory: true)

    static func approximatelyEqual(_ lhs: [Double], _ rhs: [Double], tolerance: Double = 1e-9) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { abs($0 - $1) <= tolerance }
    }

    static func sumsToOne(_ values: [Double]) -> Bool {
        abs(values.reduce(0, +) - 1) <= 1e-9
    }

    /// 칸들의 선택된 탭 URL을 시각 순서로.
    static func urls(_ layout: PaneLayout) -> [URL] {
        layout.panes.map(\.selectedTab.url)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    /// 칸 노드 JSON. 탭 URL 목록과 선택 인덱스를 받는다.
    static func paneJSON(id: String = UUID().uuidString, urls: [String], selectedIndex: Int = 0) -> String {
        let tabs = urls.map { #"{"id":"\#(UUID().uuidString)","url":"\#($0)"}"# }.joined(separator: ",")
        return #"{"kind":"pane","id":"\#(id)","tabs":[\#(tabs)],"selectedIndex":\#(selectedIndex)}"#
    }

    static func splitJSON(axis: String = "sideBySide", children: [String], fractions: [Double]?) -> String {
        let fractionsPart = fractions.map { #","fractions":[\#($0.map { "\($0)" }.joined(separator: ","))]"# } ?? ""
        return #"{"kind":"split","id":"\#(UUID().uuidString)","axis":"\#(axis)","children":[\#(children.joined(separator: ","))]\#(fractionsPart)}"#
    }

    static func layoutJSON(root: String, activePaneID: String? = nil, version: Int = 1) -> String {
        let active = activePaneID.map { #","activePaneID":"\#($0)""# } ?? ""
        return #"{"version":\#(version),"root":\#(root)\#(active)}"#
    }
}

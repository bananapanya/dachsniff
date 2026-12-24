import Foundation

/// 항목의 비교용 키(`ItemListDiff.key`). 정규화가 끝난 문자열이라 바이트로 비교한다.
/// `String`의 해시는 한글마다 정규화를 다시 해서 느리다.
public struct ItemKey: Hashable {
    public let text: String

    public init(_ url: URL) { text = ItemListDiff.key(for: url) }

    public static func == (lhs: ItemKey, rhs: ItemKey) -> Bool { lhs.text.utf8.elementsEqual(rhs.text.utf8) }

    public func hash(into hasher: inout Hasher) {
        var text = text
        text.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }
}

/// 순서가 거의 같은 앞 목록의 키. 항목마다 새로 만들면 비싸므로 거기 있는 것을 쓴다.
///
/// 잇따라 찾지 못하면 앞으로 보는 거리를 두 배씩 늘려, 한꺼번에 많이 지워진 자리(접은 폴더)를 건너뛴다.
/// 멀리 건너뛴 뒤에도 떠난 자리를 기억해, 뒤쪽 항목이 앞으로 옮겨 온 것이면 되돌아온다.
public struct KnownItemKeys {
    private static let reach = 8
    private let items: [FileItem]
    private let keys: [ItemKey]
    private var next = 0
    private var other = 0
    private var farReach = reach
    /// 순서가 크게 다른 목록에서 먼 곳을 거듭 훑지 않게 한다.
    private var budget: Int

    /// `keys`는 `items`와 같은 순서다.
    public init(items: [FileItem], keys: [ItemKey]) {
        self.items = items
        self.keys = keys
        budget = items.count * 2
    }

    /// 앞 목록과 같은 순서로 부른다. 없으면 새로 만든다.
    public mutating func key(of item: FileItem) -> ItemKey {
        if let index = find(item, from: next, reach: Self.reach) {
            next = index + 1
            farReach = Self.reach
            return keys[index]
        }
        if other != next, let index = find(item, from: other, reach: Self.reach) {
            other = next
            next = index + 1
            farReach = Self.reach
            return keys[index]
        }
        farReach = min(farReach * 2, max(items.count, Self.reach))
        let reach = min(farReach, budget)
        if reach > Self.reach {
            budget -= min(reach, items.count - min(next, items.count))
            if let index = find(item, from: next, reach: reach) {
                other = next
                next = index + 1
                farReach = Self.reach
                return keys[index]
            }
        }
        return ItemKey(item.url)
    }

    private func find(_ item: FileItem, from start: Int, reach: Int) -> Int? {
        let end = min(start + reach, items.count)
        guard start < end else { return nil }
        // 이름 비교가 URL 비교보다 싸다.
        return (start..<end).first { items[$0].name == item.name && items[$0].url == item.url }
    }
}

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
public struct KnownItemKeys {
    private let items: [FileItem]
    private let keys: [ItemKey]
    private var next = 0

    /// `keys`는 `items`와 같은 순서다.
    public init(items: [FileItem], keys: [ItemKey]) {
        self.items = items
        self.keys = keys
    }

    /// 앞 목록과 같은 순서로 부른다. 지워진 몇 개만큼만 건너뛰어 보고, 없으면 새로 만든다.
    public mutating func key(of item: FileItem) -> ItemKey {
        for index in next..<min(next + 8, items.count) where items[index].url == item.url {
            next = index + 1
            return keys[index]
        }
        return ItemKey(item.url)
    }
}

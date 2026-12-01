import Foundation

extension IndexStore {
    /// 바로 아래 자식 이름 → ID. 키는 복사본이다(이름 버퍼를 가리키는 조각을 들고 있으면 다음 삽입 때
    /// 버퍼 전체가 복사된다).
    func childrenByName(of parentID: ID) -> [[UInt8]: ID] {
        var result: [[UInt8]: ID] = [:]
        var child = firstChild[Int(parentID)]
        while child != Self.none {
            result[Array(nameBytes(child))] = child
            child = nextSibling[Int(child)]
        }
        return result
    }

    /// 목록을 넣되, 폴더에 이미 같은 이름의 자식이 있으면 새로 만들지 않고 속성만 고친다(종류가 다르면 바꿔 넣는다).
    /// 폴더가 비어 있으면 `insert`와 같다. 돌려주는 ID는 목록 순서를 따른다.
    ///
    /// 늦게 끝난 폴더 읽기(권한 확인을 기다리던 폴더)가 그 사이 갱신기가 넣은 항목과 겹치지 않게 한다.
    func insertMerging(_ listing: DirectoryListing, parent parentID: ID) -> [ID] {
        guard firstChild[Int(parentID)] != Self.none else { return insert(listing, parent: parentID) }
        var existing = childrenByName(of: parentID)
        var ids = [ID](repeating: Self.none, count: listing.items.count)
        var additions = DirectoryListing()
        additions.bytes = listing.bytes
        var positions: [Int] = []
        for (position, item) in listing.items.enumerated() {
            let name = Array(listing.bytes[item.nameRange])
            if let id = existing.removeValue(forKey: name) {
                if entryFlags(id).contains(.directory) == item.isDirectory {
                    setAttributes(
                        id, kind: item.kind, size: item.size, allocated: item.allocated, modified: item.modified
                    )
                    ids[position] = id
                    continue
                }
                removeSubtree(id)
            }
            additions.items.append(item)
            positions.append(position)
        }
        existing.removeAll()
        let added = insert(additions, parent: parentID)
        for (offset, position) in positions.enumerated() {
            ids[position] = added[offset]
        }
        return ids
    }
}

import Foundation

// MARK: - 지우기·옮기기·이름 바꾸기

extension IndexStore {
    /// 항목과 그 아래 전체를 지운다. 지운 칸은 다시 쓴다.
    func removeSubtree(_ id: ID) {
        guard isLive(id) else { return }
        unlink(id)
        if entryFlags(id).contains(.root) {
            sizeChanges?.invalidateAll()
            roots.removeAll { $0 == id }
        }
        freeSubtree(id)
    }

    /// `parentID`의 자식 여럿을 아래 전체와 함께 지운다. 하나씩 지우면 그때마다 형제 목록을 훑어, 큰 폴더를 비울 때 제곱으로 느려진다.
    func removeChildren(_ doomed: Set<ID>, of parentID: ID) {
        guard !doomed.isEmpty else { return }
        var removedAllocated: Int64 = 0
        var kept = Self.none
        var child = firstChild[Int(parentID)]
        while child != Self.none {
            let next = nextSibling[Int(child)]
            if doomed.contains(child) {
                if kept == Self.none { firstChild[Int(parentID)] = next } else { nextSibling[Int(kept)] = next }
                if entryFlags(child).contains(.directory) { sizeChanges?.insert(parentID) }
                removedAllocated += subtreeAllocated[Int(child)]
                freeSubtree(child)
            } else {
                kept = child
            }
            child = next
        }
        addToAncestors(from: parentID, -removedAllocated)
    }

    private func freeSubtree(_ id: ID) {
        var stack: [ID] = [id]
        while let current = stack.popLast() {
            var child = firstChild[Int(current)]
            while child != Self.none {
                stack.append(child)
                child = nextSibling[Int(child)]
            }
            free(current)
        }
    }

    private func free(_ id: ID) {
        let index = Int(id)
        discardName(id)
        if !entryFlags(id).contains(.root) {
            liveCount -= 1
        }
        flags[index] = 0
        subtreeAllocated[index] = 0
        parent[index] = Self.none
        firstChild[index] = Self.none
        nextSibling[index] = Self.none
        freeList.append(id)
    }

    /// 다른 부모 아래로 옮기고, `name`이 있으면 이름도 바꾼다. 아래 항목은 그대로 따라간다.
    func move(_ id: ID, to newParent: ID, name: UnsafeBufferPointer<UInt8>?) {
        guard isLive(id), isLive(newParent), id != newParent, !isAncestor(id, of: newParent) else { return }
        unlink(id)
        link(id, under: newParent)
        if let name {
            discardName(id)
            storeName(id, name: name)
            setSelfHidden(id, name.first == UInt8(ascii: "."))
        }
        refreshInheritedState(id)
    }

    func rename(_ id: ID, to name: UnsafeBufferPointer<UInt8>) {
        guard isLive(id) else { return }
        if entryFlags(id).contains(.directory) { sizeChanges?.insert(parent[Int(id)]) }
        discardName(id)
        storeName(id, name: name)
        setSelfHidden(id, name.first == UInt8(ascii: "."))
        refreshInheritedState(id)
    }

    /// 크기·수정일·종류를 고친다. 숨김이 바뀌면 아래 항목의 숨김 상태도 다시 계산한다.
    @discardableResult
    func setAttributes(
        _ id: ID, kind: EntryFlags, size newSize: Int64, allocated newAllocated: Int64, modified date: Int64
    ) -> Bool {
        guard isLive(id) else { return false }
        let index = Int(id)
        let mask: EntryFlags = [.directory, .symlink, .selfHidden]
        var current = entryFlags(id)
        guard size[index] != newSize || allocated[index] != newAllocated || modified[index] != date
            || current.intersection(mask) != kind.intersection(mask) else { return false }
        let oldOwn = ownAllocated(index)
        size[index] = newSize
        allocated[index] = newAllocated
        modified[index] = date
        let wasHidden = current.contains(.selfHidden)
        current.subtract(mask)
        current.formUnion(kind.intersection(mask))
        flags[index] = current.rawValue
        addToAncestors(from: id, ownAllocated(index) - oldOwn)
        if wasHidden != current.contains(.selfHidden) {
            refreshInheritedState(id)
        }
        return true
    }

    private func setSelfHidden(_ id: ID, _ hidden: Bool) {
        var current = entryFlags(id)
        if hidden { current.insert(.selfHidden) } else { current.remove(.selfHidden) }
        flags[Int(id)] = current.rawValue
    }

    /// 부모에서 물려받는 깊이와 숨김 상태를 `id` 아래 전체에 다시 적용한다.
    private func refreshInheritedState(_ id: ID) {
        var stack: [ID] = [id]
        while let current = stack.popLast() {
            let index = Int(current)
            let parentID = parent[index]
            var entry = entryFlags(current)
            if parentID != Self.none {
                depth[index] = depth[Int(parentID)] == .max ? .max : depth[Int(parentID)] + 1
                let inherited = entryFlags(parentID).contains(.hidden)
                if entry.contains(.selfHidden) || inherited { entry.insert(.hidden) } else { entry.remove(.hidden) }
                flags[index] = entry.rawValue
            }
            var child = firstChild[index]
            while child != Self.none {
                stack.append(child)
                child = nextSibling[Int(child)]
            }
        }
    }

    /// `ancestor`가 `id`의 상위(자신 제외)인지.
    func isAncestor(_ ancestor: ID, of id: ID) -> Bool {
        var current = parent[Int(id)]
        while current != Self.none {
            if current == ancestor { return true }
            current = parent[Int(current)]
        }
        return false
    }

    // MARK: - 이름 버퍼 정리

    /// 버려진 이름 바이트와 배열의 여유 용량을 회수한다. ID는 바뀌지 않는다.
    func compact() {
        var compacted: [UInt8] = [0]
        compacted.reserveCapacity(bytes.count - garbageBytes)
        bytes.withUnsafeBufferPointer { old in
            for index in 0..<slotCount where flags[index] & EntryFlags.live.rawValue != 0 {
                let shared = foldOffset[index] == nameOffset[index]
                let nameStart = Int(nameOffset[index])
                nameOffset[index] = UInt32(compacted.count)
                compacted.append(contentsOf: old[nameStart..<nameStart + Int(nameLength[index])])
                if shared {
                    foldOffset[index] = nameOffset[index]
                } else {
                    let foldStart = Int(foldOffset[index])
                    foldOffset[index] = UInt32(compacted.count)
                    compacted.append(contentsOf: old[foldStart..<foldStart + Int(foldLength[index])])
                }
            }
        }
        bytes = compacted
        garbageBytes = 0
        trimCapacity()
        nextGrowth = slotCount
    }

    /// 배열이 자라며 남긴 여유 용량을 돌려준다(전체 색인 직후 30~40%).
    private func trimCapacity() {
        func trimmed<T>(_ array: [T]) -> [T] {
            var copy: [T] = []
            copy.reserveCapacity(array.count)
            copy.append(contentsOf: array)
            return copy
        }
        parent = trimmed(parent)
        firstChild = trimmed(firstChild)
        nextSibling = trimmed(nextSibling)
        nameOffset = trimmed(nameOffset)
        nameLength = trimmed(nameLength)
        foldOffset = trimmed(foldOffset)
        foldLength = trimmed(foldLength)
        size = trimmed(size)
        allocated = trimmed(allocated)
        subtreeAllocated = trimmed(subtreeAllocated)
        modified = trimmed(modified)
        flags = trimmed(flags)
        depth = trimmed(depth)
        charMask = trimmed(charMask)
        freeList = trimmed(freeList)
    }

    /// 초기 색인에서는 기본 성장률을 쓴다. 정리·복원 직후부터는 새 파일 몇 개 때문에
    /// 수백만 항목짜리 배열들이 한꺼번에 두 배가 되지 않도록 조금씩 늘린다.
    func reserveForUpdates() {
        nextGrowth = slotCount + max(256, slotCount / 8)
        parent.reserveCapacity(nextGrowth)
        firstChild.reserveCapacity(nextGrowth)
        nextSibling.reserveCapacity(nextGrowth)
        nameOffset.reserveCapacity(nextGrowth)
        nameLength.reserveCapacity(nextGrowth)
        foldOffset.reserveCapacity(nextGrowth)
        foldLength.reserveCapacity(nextGrowth)
        size.reserveCapacity(nextGrowth)
        allocated.reserveCapacity(nextGrowth)
        subtreeAllocated.reserveCapacity(nextGrowth)
        modified.reserveCapacity(nextGrowth)
        flags.reserveCapacity(nextGrowth)
        depth.reserveCapacity(nextGrowth)
        charMask.reserveCapacity(nextGrowth)
    }

    /// 배열이 차지하는 대략의 바이트 수.
    var memoryFootprint: Int {
        let idArrays = (parent.capacity + firstChild.capacity + nextSibling.capacity) * MemoryLayout<ID>.stride
        let offsets = (nameOffset.capacity + foldOffset.capacity) * MemoryLayout<UInt32>.stride
        let lengths = (nameLength.capacity + foldLength.capacity) * MemoryLayout<UInt16>.stride
        let numbers = (size.capacity + allocated.capacity + subtreeAllocated.capacity + modified.capacity)
            * MemoryLayout<Int64>.stride
        let small = flags.capacity + depth.capacity + bytes.capacity + charMask.capacity * 4
        return idArrays + offsets + lengths + numbers + small + freeList.capacity * MemoryLayout<ID>.stride
    }
}

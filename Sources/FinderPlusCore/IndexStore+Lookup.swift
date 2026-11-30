import Foundation

// MARK: - 이름과 경로

extension IndexStore {
    func nameBytes(_ id: ID) -> ArraySlice<UInt8> {
        let start = Int(nameOffset[Int(id)])
        return bytes[start..<start + Int(nameLength[Int(id)])]
    }

    func name(of id: ID) -> String {
        String(decoding: nameBytes(id), as: UTF8.self)
    }

    /// 루트부터 이어 붙인 전체 경로. 루트의 이름은 이미 전체 경로다.
    func path(of id: ID) -> String {
        var chain: [ID] = []
        var current = id
        while current != Self.none {
            chain.append(current)
            if entryFlags(current).contains(.root) { break }
            current = parent[Int(current)]
        }
        var output: [UInt8] = []
        output.reserveCapacity(chain.count * 16)
        bytes.withUnsafeBufferPointer { buffer in
            for node in chain.reversed() {
                if !output.isEmpty && output != [UInt8(ascii: "/")] {
                    output.append(UInt8(ascii: "/"))
                }
                let start = Int(nameOffset[Int(node)])
                output.append(contentsOf: buffer[start..<start + Int(nameLength[Int(node)])])
            }
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// 경로를 품은 루트 중 가장 깊은 것.
    func root(containing path: String) -> ID? {
        var best: (id: ID, length: Int)?
        for root in roots {
            let rootPath = name(of: root)
            guard CanonicalPath.isSameOrDescendant(path, of: rootPath) else { continue }
            if best == nil || rootPath.utf8.count > best!.length {
                best = (root, rootPath.utf8.count)
            }
        }
        return best?.id
    }

    /// 전체 경로로 항목을 찾는다. 경로는 FSEvents가 보고하는 형태(실제 경로)여야 한다.
    func lookup(path rawPath: String) -> ID? {
        let path = CanonicalPath.trimmed(rawPath)
        guard let rootID = root(containing: path) else { return nil }
        let rootLength = Int(nameLength[Int(rootID)])
        var current = rootID
        let utf8 = Array(path.utf8)
        var start = rootLength
        while start < utf8.count {
            while start < utf8.count && utf8[start] == UInt8(ascii: "/") { start += 1 }
            guard start < utf8.count else { break }
            var end = start
            while end < utf8.count && utf8[end] != UInt8(ascii: "/") { end += 1 }
            let found = utf8.withUnsafeBufferPointer {
                lookupChild(current, name: UnsafeBufferPointer(rebasing: $0[start..<end]))
            }
            guard let found else { return nil }
            current = found
            start = end
        }
        return current
    }

    /// 바로 아래 자식 중 이름이 같은 것. 바이트가 다르면 NFC로 맞춰 한 번 더 비교한다(APFS는 정규화를 가리지 않는다).
    func lookupChild(_ parentID: ID, name: UnsafeBufferPointer<UInt8>) -> ID? {
        guard isLive(parentID) else { return nil }
        let exact: ID? = bytes.withUnsafeBufferPointer { buffer in
            var child = firstChild[Int(parentID)]
            while child != Self.none {
                let index = Int(child)
                if Int(nameLength[index]) == name.count {
                    let start = Int(nameOffset[index])
                    if name.isEmpty || memcmp(buffer.baseAddress! + start, name.baseAddress!, name.count) == 0 {
                        return child
                    }
                }
                child = nextSibling[index]
            }
            return nil
        }
        if let exact { return exact }
        guard name.contains(where: { $0 >= 0x80 }) else { return nil }
        let wanted = String(decoding: name, as: UTF8.self).precomposedStringWithCanonicalMapping
        var child = firstChild[Int(parentID)]
        while child != Self.none {
            let candidate = nameBytes(child)
            if candidate.contains(where: { $0 >= 0x80 }),
               String(decoding: candidate, as: UTF8.self).precomposedStringWithCanonicalMapping == wanted {
                return child
            }
            child = nextSibling[Int(child)]
        }
        return nil
    }

    func lookupChild(_ parentID: ID, name: String) -> ID? {
        let utf8 = Array(name.utf8)
        return utf8.withUnsafeBufferPointer { lookupChild(parentID, name: $0) }
    }
}

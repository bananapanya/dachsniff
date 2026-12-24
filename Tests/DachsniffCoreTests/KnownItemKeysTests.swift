import Foundation
import Testing
@testable import DachsniffCore

/// 앞 목록의 키를 다시 쓰는지는 결과만으로 알 수 없어, 앞 목록에 다른 폴더의 키를 넣어 두고 어느 쪽이 나오는지 본다.
@Suite struct KnownItemKeysTests {
    private func item(_ number: Int) -> FileItem {
        let name = "사진 \(number).jpg"
        return FileItem(url: URL(fileURLWithPath: "/tmp/new/\(name)", isDirectory: false), name: name, isDirectory: false)
    }

    /// `new`를 차례로 물었을 때 앞 목록에서 가져온 키의 수. 가져온 키는 모두 그 항목의 것이어야 한다.
    private func reused(old: [Int], new: [Int]) -> Int {
        let items = old.map(item)
        let keys = items.map { ItemKey(URL(fileURLWithPath: "/tmp/old/\($0.name)", isDirectory: false)) }
        var known = KnownItemKeys(items: items, keys: keys)
        var count = 0
        for number in new {
            let item = item(number), key = known.key(of: item)
            if key == ItemKey(URL(fileURLWithPath: "/tmp/old/\(item.name)", isDirectory: false)) {
                count += 1
            } else {
                #expect(key == ItemKey(item.url))
            }
        }
        return count
    }

    @Test func keepsKeysAcrossALargeRemovedBlock() {
        let old = Array(0..<2000)
        for removed in [3, 10, 100, 1500] {
            let new = old.filter { !(200..<(200 + removed)).contains($0) }
            #expect(reused(old: old, new: new) >= new.count - 10)
        }
    }

    @Test func keepsKeysAcrossALargeInsertedBlock() {
        let old = Array(0..<2000)
        let new = Array(0..<200) + Array(5000..<5700) + Array(200..<2000)
        #expect(reused(old: old, new: new) == old.count)
    }

    @Test func keepsKeysWhenLaterItemsMoveToTheFront() {
        let old = Array(0..<2000)
        let moved = Array(1500..<1520)
        #expect(reused(old: old, new: moved + old.filter { !moved.contains($0) }) >= old.count - 20)
    }

    @Test func staysCorrectWhenTheOrderIsUnrelated() {
        for _ in 0..<20 {
            let old = Array(0..<300).shuffled(), new = Array(100..<400).shuffled()
            #expect(reused(old: old, new: new) <= new.count)
        }
    }
}

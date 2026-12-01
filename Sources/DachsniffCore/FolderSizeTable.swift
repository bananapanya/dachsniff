import Foundation

/// 퀵서치 색인으로 센 폴더 크기: 폴더 아래 모든 파일이 디스크에서 차지하는 크기(할당 크기)의 합(숨김 포함).
/// 논리 크기가 아니므로 성긴 파일(Docker.raw 등)·압축 파일은 실제로 쓰는 만큼만 센다. 클론과 하드 링크는
/// 경로마다 한 번씩 센다(공유한 블록을 한 번만 세지 않으므로 `du`보다 클 수 있다).
///
/// 색인에는 디스크의 모든 항목의 크기와 부모가 있어서, 색인을 한 번 훑으면(`FileIndex.folderSizes()`) 모든 폴더의
/// 합이 나온다. 폴더마다 디스크를 다시 읽지 않으므로 수백만 항목에서도 1초 안쪽이다(WizTree와 같은 방식).
///
/// - 색인에 없는 것은 세지 않는다: 제외 폴더, 권한이 없어 읽지 못한 폴더, 다른 볼륨(볼륨 루트는 따로 센다).
/// - 만든 뒤 색인이 바뀌면 낡는다(`changeCount`로 알 수 있다). 지워진 칸은 다른 항목에 다시 쓰일 수 있어서,
///   낡은 표는 새로 만들 때까지 잠깐 틀린 값을 줄 수 있다. 쓰는 쪽은 색인이 바뀌면 다시 만든다.
///
/// 스레드 안전하다(읽기만 하고, 조회는 색인의 읽기 잠금 안에서 한다).
public final class FolderSizeTable {
    /// 만들 때의 `FileIndex.changeCount`.
    public let changeCount: Int
    /// 칸마다의 합. 파일은 자기 할당 크기, 폴더는 아래 전체의 합, 지워진 칸은 0.
    private let totals: [Int64]
    /// 표가 색인을 붙잡지 않는다(엔진을 바꾸면 옛 색인 수백 MB가 풀려야 한다).
    private weak var index: FileIndex?

    init(index: FileIndex, changeCount: Int, totals: [Int64]) {
        self.index = index
        self.changeCount = changeCount
        self.totals = totals
    }

    /// 이 표를 만든 색인이 아직 있고 그 뒤로 바뀌지 않았는지.
    public var isCurrent: Bool {
        index.map { $0.changeCount == changeCount } ?? false
    }

    /// 폴더 하나의 크기. 색인에 없거나 폴더가 아니면 nil.
    public func size(ofFolderAt path: String) -> Int64? {
        index?.read { store in
            guard let id = store.lookup(path: path), let total = total(store, id) else { return nil }
            return total
        }
    }

    /// `folder` 바로 아래 폴더들의 크기(이름 → 바이트). 폴더가 색인에 없으면 빈 사전.
    /// 이름은 색인의 것(디스크의 바이트 그대로)이다. 비교할 때는 NFC로 맞춘다(`filling`).
    public func childFolderSizes(ofFolderAt path: String) -> [String: Int64] {
        index?.read { store in
            guard let id = store.lookup(path: path), store.isLive(id) else { return [:] }
            var result: [String: Int64] = [:]
            for child in store.children(of: id) {
                guard let total = total(store, child) else { continue }
                result[store.name(of: child).precomposedStringWithCanonicalMapping] = total
            }
            return result
        } ?? [:]
    }

    /// `folder`의 항목 중 크기가 없는 폴더(패키지 포함)에 색인의 크기를 채운다. 나머지는 그대로 둔다.
    /// `folderPath`는 색인의 경로 형태(실제 경로, `/tmp`가 아니라 `/private/tmp`)여야 한다.
    public func filling(_ items: [FileItem], inFolderAt folderPath: String) -> [FileItem] {
        guard items.contains(where: { $0.isDirectory }) else { return items }
        let sizes = childFolderSizes(ofFolderAt: folderPath)
        guard !sizes.isEmpty else { return items }
        return items.map { item in
            guard item.isDirectory, let size = sizes[item.name.precomposedStringWithCanonicalMapping] else { return item }
            return item.with(size: size)
        }
    }

    private func total(_ store: IndexStore, _ id: IndexStore.ID) -> Int64? {
        guard Int(id) < totals.count, store.isLive(id), store.entryFlags(id).contains(.directory) else { return nil }
        return totals[Int(id)]
    }
}

extension FileIndex {
    /// 모든 폴더의 크기를 센다. 읽기 잠금을 잡고 색인을 한 번 훑는다(검색은 같이 돌 수 있고, 변경은 기다린다).
    /// 수백만 항목이면 수백 ms 걸리므로 메인 스레드에서 부르지 않는다.
    public func folderSizes() -> FolderSizeTable {
        lock.read {
            let totals = Self.subtreeTotals(store)
            return FolderSizeTable(index: self, changeCount: changeCounter, totals: totals)
        }
    }

    /// 루트부터 앞쪽 순서(부모가 자식보다 먼저)로 늘어놓고, 거꾸로 돌며 자기 합을 부모에 더한다.
    /// 칸 번호 순서는 쓰지 않는다: 칸은 다시 쓰이고 항목은 옮겨지므로 부모가 자식보다 뒤 번호일 수 있다.
    static func subtreeTotals(_ store: IndexStore) -> [Int64] {
        var totals = [Int64](repeating: 0, count: store.slotCount)
        var order: [IndexStore.ID] = []
        order.reserveCapacity(store.liveCount + store.roots.count)
        var stack: [IndexStore.ID] = store.roots
        while let id = stack.popLast() {
            order.append(id)
            let index = Int(id)
            if !store.entryFlags(id).contains(.directory) {
                totals[index] = max(store.allocated[index], 0)
            }
            var child = store.firstChild[index]
            while child != IndexStore.none {
                stack.append(child)
                child = store.nextSibling[Int(child)]
            }
        }
        for id in order.reversed() {
            let parent = store.parent[Int(id)]
            guard parent != IndexStore.none, !store.entryFlags(id).contains(.root) else { continue }
            totals[Int(parent)] &+= totals[Int(id)]
        }
        return totals
    }
}

extension FileItem {
    /// 크기만 바꾼 사본.
    public func with(size: Int64?) -> FileItem {
        FileItem(
            url: url, name: name, isDirectory: isDirectory, isPackage: isPackage, isHidden: isHidden,
            size: size, modifiedAt: modifiedAt, createdAt: createdAt, kind: kind)
    }
}

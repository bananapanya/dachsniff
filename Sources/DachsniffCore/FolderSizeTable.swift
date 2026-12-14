import Foundation

/// 퀵서치 색인으로 센 폴더 크기: 폴더 아래 모든 파일이 디스크에서 차지하는 크기(할당 크기)의 합(숨김 포함).
/// 논리 크기가 아니므로 성긴 파일(Docker.raw 등)·압축 파일은 실제로 쓰는 만큼만 센다. 클론과 하드 링크는
/// 경로마다 한 번씩 센다(공유한 블록을 한 번만 세지 않으므로 `du`보다 클 수 있다).
///
/// 합은 색인이 들고 있다(`IndexStore.subtreeAllocated`). 색인이 바뀔 때마다 바뀐 항목의 상위 폴더들에 차이만
/// 더하므로 다시 셀 일이 없고, 이 표는 늘 지금 색인의 값을 읽는다(WizTree처럼 폴더마다 디스크를 다시 읽지 않는다).
///
/// - 색인에 없는 것은 세지 않는다: 제외 폴더, 권한이 없어 읽지 못한 폴더, 다른 볼륨(볼륨 루트는 따로 센다).
///
/// 스레드 안전하다(조회는 색인의 읽기 잠금 안에서 한다).
public final class FolderSizeTable {
    /// 표가 색인을 붙잡지 않는다(엔진을 바꾸면 옛 색인 수백 MB가 풀려야 한다).
    private weak var index: FileIndex?

    init(index: FileIndex) {
        self.index = index
    }

    /// 이 표가 읽는 색인이 아직 있는지.
    public var isAlive: Bool { index != nil }

    /// 폴더 하나의 크기. 색인에 없거나 폴더가 아니면 nil.
    public func size(ofFolderAt path: String) -> Int64? {
        index?.read { lookup(path, children: false, in: $0).folder } ?? nil
    }

    /// `folder` 바로 아래 폴더들의 크기(이름 → 바이트). 폴더가 색인에 없으면 빈 사전.
    /// 이름은 색인의 것(디스크의 바이트 그대로)이다. 비교할 때는 NFC로 맞춘다(`filling`).
    public func childFolderSizes(ofFolderAt path: String) -> [String: Int64] {
        index?.read { lookup(path, children: true, in: $0).children } ?? [:]
    }

    /// `folder`의 폴더(패키지 포함)에 색인의 크기를 채운다. 색인에서 빠진 폴더의 이전 값은 지운다.
    /// `folderPath`는 색인의 경로 형태(실제 경로, `/tmp`가 아니라 `/private/tmp`)여야 한다.
    public func filling(_ items: [FileItem], inFolderAt folderPath: String) -> [FileItem] {
        guard items.contains(where: { $0.isDirectory }) else { return items }
        return Self.apply(childFolderSizes(ofFolderAt: folderPath), to: items)
    }

    /// 폴더 목록의 폴더 항목 크기(`filling`)와 그 폴더 자신의 크기(`size(ofFolderAt:)`)를 잠금 한 번으로 구한다.
    ///
    /// `waiting`이 false면 색인을 고치는 중(또는 고치려고 기다리는 중)일 때 기다리지 않고 nil을 준다.
    /// 폴더를 여는 길은 이것을 쓴다: 색인 갱신이 길어져도 목록은 바로 보이고, 크기는 나중에 채운다.
    /// 색인이 없어졌으면 크기 없이 그대로 준다.
    public func filling(
        _ items: [FileItem], inFolderAt folderPath: String, waiting: Bool
    ) -> (items: [FileItem], folderBytes: Int64?)? {
        let wantsChildren = items.contains(where: { $0.isDirectory })
        guard let index else { return (items, nil) }
        let body = { (store: IndexStore) in self.lookup(folderPath, children: wantsChildren, in: store) }
        let found = waiting ? index.read(body) : index.tryRead(body)
        guard let found else { return nil }
        return (wantsChildren ? Self.apply(found.children, to: items) : items, found.folder)
    }

    /// 잠금 안에서 부른다. 이름은 NFC로 맞춘다.
    private func lookup(
        _ path: String, children: Bool, in store: IndexStore
    ) -> (folder: Int64?, children: [String: Int64]) {
        guard let id = store.lookup(path: path), store.isLive(id) else { return (nil, [:]) }
        var result: [String: Int64] = [:]
        if children {
            for child in store.children(of: id) {
                guard let total = total(store, child) else { continue }
                result[store.name(of: child).precomposedStringWithCanonicalMapping] = total
            }
        }
        return (total(store, id), result)
    }

    private static func apply(_ sizes: [String: Int64], to items: [FileItem]) -> [FileItem] {
        // 크기가 그대로면 큰 목록을 복사하지 않는다.
        var result = items
        for (offset, item) in items.enumerated() where item.isDirectory {
            let size = sizes[item.name.precomposedStringWithCanonicalMapping]
            if size != item.size { result[offset] = item.with(size: size) }
        }
        return result
    }

    private func total(_ store: IndexStore, _ id: IndexStore.ID) -> Int64? {
        guard store.isLive(id), store.entryFlags(id).contains(.directory) else { return nil }
        return store.subtreeAllocated[Int(id)]
    }
}

extension FileIndex {
    /// 폴더 크기 표. 합은 색인이 늘 맞춰 두므로 만드는 데 드는 일이 없다.
    public func folderSizes() -> FolderSizeTable {
        FolderSizeTable(index: self)
    }
}

extension FileItem {
    /// 크기만 바꾼 사본.
    public func with(size: Int64?) -> FileItem {
        FileItem(
            url: url, name: name, isDirectory: isDirectory, isLink: isLink, isPackage: isPackage, isHidden: isHidden,
            size: size, modifiedAt: modifiedAt, createdAt: createdAt, kind: kind)
    }
}

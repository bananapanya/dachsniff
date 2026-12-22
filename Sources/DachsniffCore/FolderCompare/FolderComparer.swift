import Foundation

/// 두 폴더를 위에서부터 나란히 읽어 서로 다른 항목을 찾는다.
///
/// - 크기와 수정일이 같으면 같은 파일로 본다(파일 내용은 읽지 않는다). 크기는 같고 수정일만 다르면 `.datesDiffer`로 두고,
///   정말 다른지는 `FolderContentChecker`가 내용을 읽어 가린다.
/// - 내용까지 비교하기로 했으면(`checksContents`) 크기와 수정일이 같은 파일도 `FolderContentChecker`가 읽는다.
/// - 숨김 파일도 비교한다. macOS와 NAS가 스스로 만드는 항목(`FolderCompareNames`)과 안에 연결된 다른 디스크는 건너뛴다.
/// - 심볼릭 링크는 따라가지 않고 가리키는 경로를 비교한다.
/// - 권한, 태그 같은 속성의 차이는 보지 않는다.
/// - 읽지 못한 폴더의 내용은 "없음"으로 보지 않고 `unread`로 알린다.
public final class FolderComparer {
    public struct Progress: Equatable {
        /// 양쪽에서 살펴본 항목 수의 합.
        public var examinedCount = 0
        /// 방금 읽은 폴더의 상대 경로. 맨 위면 빈 문자열.
        public var currentPath = ""

        public init() {}
    }

    public enum Failure: Error, Equatable {
        /// 양쪽이 같은 폴더다.
        case sameFolder
        case notFound(FolderCompareSide)
        case permissionDenied(FolderCompareSide)
        case unreadable(FolderCompareSide)
        /// 비교하는 동안 한쪽 폴더가 사라졌다(디스크를 뽑았거나 네트워크가 끊겼다).
        case disconnected(FolderCompareSide)
    }

    /// 볼륨의 성질 대신 쓸 값. 디스크 이미지 없이 시험할 때 쓴다.
    struct Tuning {
        var ignoresCase: Bool?
        var usesAttributeFiles: Bool?
        var dateTolerance: Int64?
        /// 폴더 한 단계를 읽는 함수. 읽지 못하는 폴더를 흉내 낼 때 쓴다.
        var list = DirectoryScanner.list
    }

    private let roots: BothSides<URL>
    private let checksContents: Bool
    private let cancellation: SearchCancellation
    var tuning = Tuning()

    /// - Parameters:
    ///   - checksContents: 크기와 수정일이 같은 파일도 내용을 비교할지.
    ///   - cancellation: 취소하면 `run`이 곧 nil을 돌려준다. 응답 없는 볼륨에 묶여 있어도 기다리지 않는다.
    public init(left: URL, right: URL, checksContents: Bool = false, cancellation: SearchCancellation = SearchCancellation()) {
        roots = BothSides(left: left, right: right)
        self.checksContents = checksContents
        self.cancellation = cancellation
    }

    /// 끝날 때까지 부른 스레드를 막는다. 취소하면 nil.
    /// - Parameter onProgress: 0.1초에 한 번까지, 읽는 스레드에서 불린다.
    public func run(onProgress: @escaping (Progress) -> Void = { _ in }) throws -> FolderComparison? {
        let sides = BothSides(left: try resolve(.left), right: try resolve(.right))
        guard sides.left.identity != sides.right.identity else { throw Failure.sameFolder }
        let folders = BothSides(
            left: sides.left.noting(sides.right), right: sides.right.noting(sides.left)
        )
        let paths = folders.map(\.path)
        let mayRoundDates = sides.left.identity.device != sides.right.identity.device
            && (Self.isFAT(paths.left) || Self.isFAT(paths.right))
        let rules = FolderCompareRun.Rules(
            ignoresCase: tuning.ignoresCase ?? (Self.ignoresCase(paths.left) || Self.ignoresCase(paths.right)),
            hidesAttributeFiles: tuning.usesAttributeFiles
                ?? (FileSystemPrimitives.usesAttributeFiles(paths.left) || FileSystemPrimitives.usesAttributeFiles(paths.right)),
            // FAT은 수정일을 2초 단위로 적는다. 다른 볼륨에서까지 봐주면 복사하자마자 고친 파일을 같다고 하게 된다.
            dateTolerance: tuning.dateTolerance ?? (mayRoundDates ? 2 : 0),
            checksContents: checksContents,
            list: tuning.list
        )
        let run = FolderCompareRun(folders: folders, rules: rules, cancellation: cancellation, onProgress: onProgress)
        guard let outcome = run.finish() else { return nil }
        if let root = outcome.unread.first(where: { $0.path.isEmpty }) { throw Failure.unreadable(root.side) }
        if outcome.unreadCount > 0 {
            for side in FolderCompareSide.allCases
            where FileItemIdentity(URL(fileURLWithPath: paths[side])) != folders[side].identity {
                throw Failure.disconnected(side)
            }
        }
        return outcome.comparison(roots: roots, checksContents: checksContents)
    }

    private func resolve(_ side: FolderCompareSide) throws -> FolderCompareRun.Folder {
        guard let path = FileSystemPrimitives.realPath(roots[side]) else {
            throw errno == EACCES || errno == EPERM ? Failure.permissionDenied(side) : Failure.notFound(side)
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard let identity = FileItemIdentity(url), FileSystemPrimitives.isDirectory(url) else { throw Failure.notFound(side) }
        // 맨 위 폴더를 읽을 수 없으면 바로 까닭을 알린다. 개인정보 보호로 막힌 폴더는 열어 봐야 알 수 있다.
        if case .failure(let failure) = tuning.list(path) {
            throw failure == .permissionDenied ? Failure.permissionDenied(side) : Failure.unreadable(side)
        }
        return FolderCompareRun.Folder(path: path, identity: identity, isVolumeRoot: Self.isVolumeRoot(path))
    }

    private static func isVolumeRoot(_ path: String) -> Bool {
        volumeInfo(path).map { text($0.f_mntonname) } == path
    }

    private static func isFAT(_ path: String) -> Bool {
        volumeInfo(path).map { text($0.f_fstypename) } == "msdos"
    }

    private static func volumeInfo(_ path: String) -> statfs? {
        var info = statfs()
        return statfs(path, &info) == 0 ? info : nil
    }

    /// C 구조체에 든, 0으로 끝나는 문자열.
    private static func text<Characters>(_ characters: Characters) -> String {
        withUnsafeBytes(of: characters) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static func ignoresCase(_ path: String) -> Bool {
        pathconf(path, _PC_CASE_SENSITIVE) != 1
    }
}

private extension FolderCompareRun.Folder {
    /// 다른 쪽 폴더가 이 폴더 안에 있으면(백업을 원본 안에 둔 경우) 비교에서 빼도록 적어 둔다.
    func noting(_ other: FolderCompareRun.Folder) -> FolderCompareRun.Folder {
        var folder = self
        if FileSystemPrimitives.lineage(of: URL(fileURLWithPath: other.path)).contains(identity) {
            folder.otherRoot = (CanonicalPath.lastComponent(of: other.path), other.identity)
        }
        return folder
    }
}

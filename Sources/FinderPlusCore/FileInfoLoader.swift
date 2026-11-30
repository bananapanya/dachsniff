import Foundation

/// 항목 하나의 `FileInfo`를 읽는다. 디스크와 xattr를 읽으므로 백그라운드에서 부른다.
public struct FileInfoLoader {
    private static let keys: Set<URLResourceKey> = [
        .localizedNameKey, .nameKey, .hasHiddenExtensionKey, .localizedTypeDescriptionKey,
        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey,
        .fileSizeKey, .totalFileAllocatedSizeKey,
        .creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
        .isUserImmutableKey, .isHiddenKey,
        .volumeLocalizedNameKey, .volumeNameKey,
        .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey,
    ]

    public init() {}

    /// 항목이 없으면 오류를 던진다. 그 밖의 읽을 수 없는 필드는 비어 있는 값으로 둔다.
    public func load(_ url: URL) throws -> FileInfo {
        // 같은 URL 객체는 리소스 값을 캐시하므로 새 객체로 읽어 항상 최신 값을 얻는다.
        // isDirectory를 명시해 심볼릭 링크를 따라가며 stat하지 않게 한다.
        let fresh = URL(fileURLWithPath: url.path, isDirectory: false)
        let values = try fresh.resourceValues(forKeys: Self.keys)
        let attributes = (try? FileManager.default.attributesOfItem(atPath: fresh.path)) ?? [:]

        let isSymbolicLink = values.isSymbolicLink ?? false
        let isAlias = values.isAliasFile ?? false
        let isDirectory = values.isDirectory ?? false
        let isPackage = values.isPackage ?? false
        let parentURL = fresh.deletingLastPathComponent()
        let fileName = values.name ?? fresh.lastPathComponent

        return FileInfo(
            url: url,
            displayName: values.localizedName ?? fileName,
            fileName: fileName,
            pathExtension: fresh.pathExtension,
            isExtensionHidden: values.hasHiddenExtension ?? false,
            kind: values.localizedTypeDescription ?? "",
            isDirectory: isDirectory,
            isPackage: isPackage,
            isSymbolicLink: isSymbolicLink,
            isAlias: isAlias,
            linkTarget: linkTarget(fresh, isSymbolicLink: isSymbolicLink, isAlias: isAlias),
            size: isDirectory ? nil : values.fileSize.map(Int64.init),
            sizeOnDisk: isDirectory ? nil : values.totalFileAllocatedSize.map(Int64.init),
            createdAt: values.creationDate,
            modifiedAt: values.contentModificationDate,
            lastOpenedAt: Self.lastUsedDate(fresh) ?? values.contentAccessDate,
            parentURL: parentURL,
            isLocked: values.isUserImmutable ?? false,
            isHidden: values.isHidden ?? false,
            ownerName: attributes[.ownerAccountName] as? String,
            groupName: attributes[.groupOwnerAccountName] as? String,
            permissions: (attributes[.posixPermissions] as? NSNumber).map { PosixPermissions(mode: $0.uint16Value) },
            whereFroms: Self.whereFroms(fresh),
            comment: Self.comment(fresh),
            volumeName: values.volumeLocalizedName ?? values.volumeName,
            volumeAvailableCapacity: (values.volumeAvailableCapacityForImportantUsage)
                ?? values.volumeAvailableCapacity.map(Int64.init),
            volumeTotalCapacity: values.volumeTotalCapacity.map(Int64.init)
        )
    }

    /// 여러 항목. 읽지 못한 항목은 빠지고 `failures`에 이유가 담긴다.
    public func load(_ urls: [URL]) -> (infos: [FileInfo], failures: [URL: Error]) {
        var infos: [FileInfo] = []
        var failures: [URL: Error] = [:]
        for url in urls {
            do { infos.append(try load(url)) } catch { failures[url] = error }
        }
        return (infos, failures)
    }

    public func summary(for urls: [URL]) -> FileInfoSummary {
        FileInfoSummary(load(urls).infos)
    }

    // MARK: - 개별 필드

    private func linkTarget(_ url: URL, isSymbolicLink: Bool, isAlias: Bool) -> URL? {
        if isSymbolicLink {
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else {
                return nil
            }
            // 상대 경로 링크는 링크가 있는 폴더 기준이다.
            return URL(fileURLWithPath: destination, relativeTo: url.deletingLastPathComponent()).standardized
        }
        if isAlias {
            return try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
        }
        return nil
    }

    /// Spotlight가 남기는 "마지막으로 연 날짜"(`timespec` 16바이트).
    static func lastUsedDate(_ url: URL) -> Date? {
        guard let data = ExtendedAttributes.read(ExtendedAttributes.lastUsedDate, at: url), data.count >= 16 else {
            return nil
        }
        let seconds = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 0, as: Int64.self) }
        let nanoseconds = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: Int64.self) }
        guard seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(seconds) + TimeInterval(nanoseconds) / 1_000_000_000)
    }

    static func whereFroms(_ url: URL) -> [String] {
        ExtendedAttributes.readPropertyList(ExtendedAttributes.whereFroms, at: url) as? [String] ?? []
    }

    static func comment(_ url: URL) -> String? {
        ExtendedAttributes.readPropertyList(ExtendedAttributes.finderComment, at: url) as? String
    }
}

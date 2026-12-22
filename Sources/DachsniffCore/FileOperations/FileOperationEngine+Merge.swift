import Foundation

/// 폴더 병합.
extension FileOperationEngine {
    /// 폴더 안의 항목을 기존 폴더로 하나씩 옮기거나 복사한다. 안에서 겹치면 다시 묻는다.
    /// 이동이면 다 옮긴 뒤 빈 원본 폴더를 지운다.
    func merge(_ source: URL, into existing: URL, mode: TransferMode, only: [URL]? = nil) throws -> URL {
        if mode == .move { try requireCompanionCarried(byMoving: source) }
        // FileManager가 주는 URL은 링크를 푼 경로일 수 있다. 두 목록의 경로가 같은 꼴이 되게 이름으로 만든다.
        let listed = try only ?? fileManager.contentsOfDirectory(atPath: source.path).map { source.appendingPathComponent($0) }
        let hidden = only == nil ? AttributeFile.hidden(in: source, from: listed) : []
        let uncounted = Set(hidden.map(\.path))
        let (children, companions) = Self.paired(listed + hidden)
        let initialFailures = failures.count
        var failedChildren: [URL] = []
        var carried: [URL] = [], missing: [URL] = []
        defer {
            noteLeftOut(missing)
            if failures.count > initialFailures {
                retrySelection.children[source.path] = failedChildren
                retrySelection.remember(source)
                retrySelection.remember(existing)
            }
        }
        context.addCompleted(items: 1)
        for child in children {
            try context.checkpoint()
            // Finder처럼 .DS_Store 충돌은 묻지 않는다. 대상 쪽 것을 그대로 둔다.
            if [".DS_Store", "._.DS_Store"].contains(child.lastPathComponent),
               FileSystemPrimitives.exists(existing.appendingPathComponent(child.lastPathComponent)) {
                if mode == .move { try? fileManager.removeItem(at: child) }
                continue
            }
            let handling = companions.contains(child.path) ? handling(of: child, into: existing, mode: mode) : .ordinary
            if handling != .ordinary {
                if !uncounted.contains(child.path) { try countSkipped(child, into: existing, mode: mode) }
                if handling == .carried { carried.append(child) } else { missing.append(child) }
                continue
            }
            let before = failures.count
            defer {
                if failures.count > before {
                    failedChildren.append(child)
                    retrySelection.remember(child)
                }
            }
            context.setCurrentItem(child)
            do {
                if uncounted.contains(child.path) {
                    // FileManager로 센 합계에 없는 파일이다. 옮기면서 더해질 만큼 미리 뺀다.
                    let extra = try totals(of: child, into: existing, mode: mode)
                    context.addCompleted(items: -extra.items, bytes: -extra.bytes)
                }
                _ = try transfer(child, into: existing, mode: mode)
            } catch let error as FileOperationCancelled {
                throw error
            } catch let error as FileOperationStopped {
                throw error
            } catch {
                failures.append(.classify(error, url: child))
            }
        }
        if mode == .move {
            do {
                try FileSystemPrimitives.removeEmptyFolder(source, disposable: carried)
                record(.removedEmptyFolder(source))
            } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOTEMPTY) {
                // 건너뛰거나 실패한 항목이 남아 있다.
            } catch {
                failures.append(.classify(error, url: source))
            }
        }
        return existing
    }
}

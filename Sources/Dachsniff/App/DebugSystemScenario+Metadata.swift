import AppKit
import DachsniffCore

extension DebugSystemScenario {
    func checkBatchTags(_ done: @escaping () -> Void) {
        let files = [url("일반.txt"), url("오류.txt")]
        let tags = [StandardTags.tag(for: .green)!, StandardTags.tag(for: .orange)!]
        var changed: [URL] = []
        let token = NotificationObservation(name: TagCenter.didChangeNotification, object: nil, receiving: { note in
            changed.append(contentsOf: note.userInfo?[TagCenter.changedURLsKey] as? [URL] ?? [])
        })
        TagCenter.shared.apply(adding: tags, removing: [], to: files) { selection in
            let ok = changed == files && tags.allSatisfy { selection.state(of: $0) == .all }
            DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · 여러 태그를 붙여도 파일마다 한 번만 알림")
            withExtendedLifetime(token) { done() }
        }
    }

    /// 실제 iCloud 명령은 보내지 않고, 메뉴를 다시 열지 않아도 가짜 상태가 반영되는지 본다.
    func checkColdMenu(_ done: @escaping () -> Void) {
        select(["클라우드.pdf", "받은 파일.txt"])
        let decorations = browser.interactions.decorations
        decorations.reset()
        let menu = browser.makeContextMenu()
        MainActor.assumeIsolated { browser.contextMenuController.rebuild() }
        let actions = menu.items.filter {
            $0.action == #selector(BrowserViewController.downloadCloudItems(_:))
                || $0.action == #selector(BrowserViewController.evictCloudItems(_:))
        }
        let deferred = actions.allSatisfy(\.isHidden) && decorations.cachedDecoration(for: url("클라우드.pdf")) == nil
        wait("열린 메뉴의 iCloud 명령", until: { actions.count == 2 && actions.allSatisfy { !$0.isHidden && $0.isEnabled } }) {
            let ready = actions.count == 2 && actions.allSatisfy { !$0.isHidden && $0.isEnabled }
            DebugSnapshot.log("  \(deferred && ready ? "확인" : "확인 실패") · iCloud 명령 비동기 표시")
            // 캐시를 비운 뒤에도 원래 화면의 나머지 항목이 후속 알림을 받게 한다.
            for item in self.browser.activeView.items { _ = decorations.decoration(for: item.url) }
            done()
        }
    }

    func checkDecorationReset(_ done: @escaping () -> Void) {
        let decorations = ItemDecorationController()
        let file = url("클라우드.pdf")
        let other = url("메모.md")
        var stale = false
        _ = decorations.menuCloudStates(for: [file]) { _ in stale = true }
        // 첫 묶음을 보낸 직후, 그 응답이 메인 큐로 오기 전에 같은 경로를 다시 요청한다.
        DispatchQueue.main.async {
            decorations.reset()
            decorations.invalidate([other])
            _ = decorations.decoration(for: file)
            self.wait("돌아온 폴더의 배지", until: { decorations.cachedDecoration(for: file) != nil }) {
                let fresh = decorations.cachedDecoration(for: file)?.cloud.canDownload == true
                let ignored = decorations.cachedDecoration(for: other) == nil
                DebugSnapshot.log("  \(fresh && ignored && !stale ? "확인" : "확인 실패") · 같은 경로 재요청과 다른 탭 알림 무시")
                done()
            }
        }
    }

    func checkSlowIcon(_ done: @escaping () -> Void) {
        let gate = DispatchSemaphore(value: 0)
        let lookup = BoundedLookup<Int>(label: "Dachsniff.snapshot.icon", countLimit: 2) { _ in
            _ = gate.wait(timeout: .now() + 2)
            return 1
        }
        let file = url("메모.md")
        var arrived = false
        let token = lookup.observe { keys in arrived = keys.contains(ItemListDiff.key(for: file)) }
        let start = DispatchTime.now().uptimeNanoseconds
        let first = lookup.value(forPath: file.path, waitForResult: false) { 0 }
        let elapsed = (DispatchTime.now().uptimeNanoseconds - start) / 1_000
        gate.signal()
        wait("아이콘 갱신 알림", until: { arrived }) {
            let final = lookup.value(forPath: file.path, waitForResult: false) { 0 }
            let ok = first == 0 && arrived && final == 1 && elapsed < 100_000
            DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · 아이콘 자리 표시 \(elapsed)µs, 이후 실제 값으로 갱신")
            withExtendedLifetime(token) { done() }
        }
    }

    func checkSlowVolume(_ done: @escaping () -> Void) {
        let bar = BrowserStatusBar()
        let gate = DispatchSemaphore(value: 0)
        let slow = url("USB")
        let current = url("폴더")
        var requests: [URL] = []
        bar.volumeReader = { folder in
            DispatchQueue.main.async { requests.append(folder) }
            if folder == slow { _ = gate.wait(timeout: .now() + 3) }
            return folder.lastPathComponent
        }
        bar.loadVolume(for: slow)
        wait("이전 볼륨 조회 시작", until: { !requests.isEmpty }) {
            for _ in 0..<30 {
                bar.loadVolume(for: Self.root)
                bar.loadVolume(for: current)
            }
            self.wait("새 폴더의 용량 표시", timeout: 2, until: { bar.volumeText == current.lastPathComponent }) {
                let switched = bar.volumeText == current.lastPathComponent
                gate.signal()
                self.after(0.2) {
                    let ok = switched && requests == [slow, current] && bar.volumeText == current.lastPathComponent
                    DebugSnapshot.log("  \(ok ? "확인" : "확인 실패") · 연속 탐색 60회 중 마지막 폴더만 조회, 이전 응답 무시")
                    done()
                }
            }
        }
    }
}

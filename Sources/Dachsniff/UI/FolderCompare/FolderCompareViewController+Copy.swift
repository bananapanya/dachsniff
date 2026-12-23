import AppKit
import DachsniffCore

// MARK: - 한쪽으로 복사
//
// 복사는 앱의 파일 작업 큐가 한다(진행률 창, 실행 취소, 실패 뒤 다시 시도가 다른 복사와 같다).
// 끝나면 같아진 줄만 뺀다. 건너뛰거나 실패한 줄은 남는다.

extension FolderCompareViewController {
    @objc func copyToLeft(_ sender: Any?) { copySelection(to: .left) }
    @objc func copyToRight(_ sender: Any?) { copySelection(to: .right) }

    /// 고른 줄이 저절로 모두 사라지면 단추의 뜻이 "고른 것"에서 "빠진 것 전부"로 바뀐다. 그 직후의 클릭은 두 번 클릭의
    /// 두 번째이거나 바뀌기 전의 단추를 누르려던 것이므로 무시한다.
    private func copySelection(to side: FolderCompareSide) {
        guard ProcessInfo.processInfo.systemUptime - selectionVanishedAt >= NSEvent.doubleClickInterval else { return }
        copy(results.selectedRows, to: side)
    }

    /// 단추를 누르면 복사할 줄. 고른 것이 없으면 보이는 줄 중 기본으로 복사할 것(`isCopiedByDefault`).
    func candidates(to side: FolderCompareSide, from selected: [FolderCompareRow]? = nil) -> [FolderCompareRow] {
        let selected = selected ?? results.selectedRows
        // 이름으로 다 거르기 전에는 보이는 줄이 찾는 것보다 많다. 그것을 모두 복사하지 않게 한다.
        if selected.isEmpty, nameMatcher.isPending { return [] }
        let rows = selected.isEmpty
            ? results.rows.filter { $0.isCopiedByDefault(to: side) }
            : selected.filter { $0.canCopy(to: side) }
        return copying.isEmpty ? rows : rows.filter { copying[$0.id] == nil }
    }

    /// 대치하는 항목이 있으면 먼저 묻는다.
    func copy(_ selected: [FolderCompareRow], to side: FolderCompareSide) {
        guard let comparison = session.comparison else { return }
        let plan = comparison.copyPlan(to: side, rows: candidates(to: side, from: selected))
        guard !plan.copies.isEmpty else { return NSSound.beep() }
        let generation = session.generation
        let start: () -> Void = { [weak self] in
            guard let self, self.session.generation == generation else { return }
            self.start(plan, of: generation)
        }
        guard let question = FolderCompareText.confirmation(plan) else { return start() }
        confirm(question.title, question.details) { if $0 { start() } }
    }

    private func start(_ plan: FolderCopyPlan, of generation: Int) {
        for id in plan.rowIDs { copying[id] = plan.side }
        copiedPaths[plan.side].formUnion(plan.paths)
        message = nil
        showRows()
        updateControls()
        fileOperations.perform(.copyEach(plan.copies), window: view.window) { [weak self] result in
            // 실패한 항목을 다시 시도하면 또 불린다.
            self?.finish(plan, of: generation, result)
        }
    }

    private func finish(_ plan: FolderCopyPlan, of generation: Int, _ result: FileOperationResult) {
        // 그 사이 다시 비교했으면 줄 번호가 다르다. 폴더가 바뀌었다는 알림이 이어서 온다.
        guard session.generation == generation else { return }
        // 이 콜백 바로 다음에 오는 변경 알림만 건너뛴다.
        skipsNextChange = true
        DispatchQueue.main.async { [weak self] in self?.skipsNextChange = false }

        let outcome = plan.outcome(of: result)
        for id in plan.rowIDs { copying[id] = nil }
        if outcome.isOutdated { isOutdated = true }
        if !outcome.copiedRowIDs.isEmpty { message = FolderCompareText.copied(to: plan.side, count: outcome.copiedRowIDs.count) }
        session.removeRows(outcome.copiedRowIDs)
        showRows()
        updateControls()
    }

    /// 대치 확인. 창에 다른 시트가 있으면 앱 모달로 묻는다.
    func askInSheet(title: String, details: String, reply: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details
        alert.addButton(withTitle: "바꾸기")
        alert.addButton(withTitle: "취소")
        let answer: (NSApplication.ModalResponse) -> Void = { reply($0 == .alertFirstButtonReturn) }
        guard let window = view.window, window.attachedSheet == nil else { return answer(alert.runModal()) }
        alert.beginSheetModal(for: window, completionHandler: answer)
    }
}

import AppKit
import DachsniffCore

extension BrowserCollectionPanel {
    private var selectedEntries: [TrashEntry] {
        table.selectedRowIndexes.compactMap { index in
            guard rows.indices.contains(index), case .trash(let entry) = rows[index].destination else { return nil }
            return entry
        }
    }

    func configureTrash() {
        table.allowsMultipleSelection = true
        table.tableColumns.last?.title = "원래 위치"
        let restore = add("되돌려 놓기", #selector(restoreOriginal))
        let choose = add("다른 위치로…", #selector(restoreElsewhere))
        let remove = add("영구 삭제…", #selector(deleteSelected))
        let empty = add("비우기…", #selector(emptyTrash))
        add("새로 고침", #selector(refreshTrash))
        onSelection = { [weak self] in
            guard let self else { return }
            let items = self.selectedEntries
            restore.isEnabled = !items.isEmpty && items.allSatisfy { $0.originalURL != nil }
            choose.isEnabled = !items.isEmpty
            remove.isEnabled = !items.isEmpty
            empty.isEnabled = !self.rows.isEmpty
        }
        trashObservation = browser?.fileOperations?.queue.observeCompletions { [weak self] _ in self?.refreshTrash() }
        refreshTrash()
    }

    @objc private func refreshTrash() {
        generation += 1
        let expected = generation
        display([], message: "휴지통을 읽는 중…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = TrashCatalog(defaults: AppStorage.defaults).read()
            DispatchQueue.main.async {
                guard let self, self.generation == expected else { return }
                let items = result.items.map { item in
                    Row(name: item.url.lastPathComponent, detail: item.originalURL?.path ?? "알 수 없음 · 다른 위치로 복원 가능",
                        destination: .trash(item))
                }
                let message = result.errors.isEmpty ? "\(BrowserStatusText.count(items.count))개 항목" : "일부 위치에 접근할 수 없습니다. " + result.errors.joined(separator: "\n")
                self.display(items, message: message)
            }
        }
    }

    private func perform(_ operation: FileOperation) {
        guard let operations = browser?.fileOperations else { return }
        display([], message: operation.progressTitle)
        operations.perform(operation, window: panel)
    }

    @objc private func restoreOriginal() {
        let entries = selectedEntries
        let items = entries.compactMap { entry in
            entry.originalURL.map { TrashedItem(entry: entry, destination: $0) }
        }
        guard !items.isEmpty, items.count == entries.count else { return }
        perform(.restoreFromTrash(items))
    }

    @objc private func restoreElsewhere() {
        let items = selectedEntries
        guard !items.isEmpty else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.prompt = "복원"
        picker.beginSheetModal(for: panel) { [weak self] response in
            guard response == .OK, let folder = picker.url else { return }
            self?.perform(.restoreFromTrash(items.map {
                let name = ($0.originalURL ?? $0.url).lastPathComponent
                return TrashedItem(entry: $0, destination: folder.appendingPathComponent(name, isDirectory: $0.url.hasDirectoryPath))
            }))
        }
    }

    @objc private func deleteSelected() { confirmDelete(selectedEntries, entireList: false) }

    @objc private func emptyTrash() {
        let entries = rows.compactMap { row -> TrashEntry? in
            if case .trash(let entry) = row.destination { return entry }
            return nil
        }
        confirmDelete(entries, entireList: true)
    }

    private func confirmDelete(_ entries: [TrashEntry], entireList: Bool) {
        guard !entries.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical
        let subject = entireList ? "목록에 표시된" : "선택한"
        alert.messageText = "\(subject) 항목 \(entries.count)개를 영구 삭제할까요?"
        let names = entries.prefix(5).map { $0.url.lastPathComponent }.joined(separator: ", ")
        alert.informativeText = "이 작업은 실행 취소할 수 없습니다.\n" + names + (entries.count > 5 ? " 외 \(entries.count - 5)개" : "")
        alert.addButton(withTitle: "취소").keyEquivalent = "\u{1b}"
        let delete = alert.addButton(withTitle: "영구 삭제")
        delete.hasDestructiveAction = true
        delete.keyEquivalent = ""
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            self?.perform(.deleteTrash(entries))
        }
    }
}

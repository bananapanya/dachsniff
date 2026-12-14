import AppKit

// MARK: - NSOutlineViewDataSource

extension SidebarViewController: NSOutlineViewDataSource {
    func children(of item: Any?) -> [SidebarItem] {
        guard let item = item as? SidebarItem else { return [favoritesGroup, locationsGroup] + (smartItems.isEmpty ? [] : [smartGroup]) + [tagsGroup] }
        if item === favoritesGroup { return favoriteItems }
        if item === locationsGroup { return shortcuts + volumeItems }
        if item === smartGroup { return smartItems }
        if item === tagsGroup { return tagItems }
        return []
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        children(of: item)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? SidebarItem)?.isGroup ?? false
    }
}

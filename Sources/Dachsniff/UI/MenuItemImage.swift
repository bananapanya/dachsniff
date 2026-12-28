import AppKit

extension NSMenuItem {
    /// 이름만으로 알기 어려운 그림(앱·폴더 아이콘, 테마 색)을 항상 보이게 넣는다.
    ///
    /// macOS 27 SDK로 만든 앱에서는 메뉴 항목의 그림이 기본으로 숨는다. 명령 옆의 장식용 기호는 `image`에 바로 넣어 시스템을 따른다.
    func setAlwaysVisibleImage(_ image: NSImage?) {
        self.image = image
        #if compiler(>=6.4)
        if #available(macOS 27, *) { preferredImageVisibility = .visible }
        #endif
    }
}

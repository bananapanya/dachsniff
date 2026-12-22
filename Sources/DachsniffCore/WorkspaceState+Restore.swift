import Foundation

extension WorkspaceState {
    /// 실행할 때 띄울 작업 공간. 읽은 상태가 없거나(첫 실행·깨진 파일) 창이 없으면 마지막으로 닫은 창을,
    /// 그것도 없으면 `fallbackURL` 탭 하나짜리 창 하나로 시작한다. 사라진 폴더의 탭은 `fallbackURL`로 바꾼다.
    public static func restored(
        from loaded: WorkspaceState?,
        fallbackURL: URL,
        directoryExists: (URL) -> Bool = PaneLayout.directoryMayExist()
    ) -> WorkspaceState {
        guard var state = loaded else {
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: fallbackURL))])
        }
        if state.windows.isEmpty {
            state.windows = [state.lastClosedWindow ?? WindowState(layout: PaneLayout(url: fallbackURL))]
        }
        state.sanitize(fallbackURL: fallbackURL, directoryExists: directoryExists)
        return state
    }

    /// 창이 하나도 없을 때 다시 열 창: 마지막으로 닫은 창(사라진 폴더는 `fallbackURL`로), 없으면 `fallbackURL` 창.
    /// 위치는 그대로 두되, 열려 있는 창이 없으므로 겹칠 걱정은 없다.
    public func reopenedWindow(
        fallbackURL: URL,
        directoryExists: (URL) -> Bool = PaneLayout.directoryMayExist()
    ) -> WindowState {
        guard var window = lastClosedWindow else { return WindowState(layout: PaneLayout(url: fallbackURL)) }
        window.sanitize(fallbackURL: fallbackURL, directoryExists: directoryExists)
        return window
    }
}

import Foundation

extension WorkspaceState {
    /// 실행할 때 띄울 작업 공간. 읽은 상태가 없거나(첫 실행·깨진 파일) 창이 없으면
    /// `fallbackURL` 탭 하나짜리 창 하나로 시작한다. 있으면 사라진 폴더의 탭을 `fallbackURL`로 바꾼다.
    public static func restored(
        from loaded: WorkspaceState?,
        fallbackURL: URL,
        directoryExists: (URL) -> Bool = PaneLayout.directoryExists
    ) -> WorkspaceState {
        guard var state = loaded, !state.windows.isEmpty else {
            return WorkspaceState(windows: [WindowState(layout: PaneLayout(url: fallbackURL))])
        }
        state.sanitize(fallbackURL: fallbackURL, directoryExists: directoryExists)
        return state
    }
}

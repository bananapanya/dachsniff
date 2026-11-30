import Foundation

extension PaneLayout {
    /// 복원한 레이아웃을 파일 시스템에 맞춘다. `directoryExists`가 false인 탭은 `fallbackURL`로 바꾼다.
    /// 탭과 칸은 지우지 않으므로 배치는 그대로 남는다. 바꾼 탭 수를 돌려준다.
    @discardableResult
    public mutating func sanitize(fallbackURL: URL, directoryExists: (URL) -> Bool) -> Int {
        var replaced = 0
        root.forEachPane { pane in
            for index in pane.tabs.indices where !directoryExists(pane.tabs[index].url) {
                pane.tabs[index].url = fallbackURL
                replaced += 1
            }
        }
        return replaced
    }

    /// `sanitize`에 넘길 기본 검사: 경로가 있고 폴더(또는 폴더를 가리키는 링크)인지.
    public static func directoryExists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

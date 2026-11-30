import Foundation

/// 보기 방식을 바꿀 때의 결정들(어느 화면을 쓸지, 선택을 어떻게 옮길지, 컬럼 줄을 어디서 시작할지).
public enum ViewModeSwitch {
    /// 실제로 띄울 화면. 컬럼 보기는 여러 폴더의 항목이 섞인 검색 결과를 컬럼으로 늘어놓을 수 없어,
    /// 결과를 보여 주는 동안만 목록으로 보여 준다(기억한 보기 방식은 그대로 컬럼이다).
    public static func effectiveMode(_ mode: ViewMode, isShowingSearchResults: Bool) -> ViewMode {
        mode == .column && isShowingSearchResults ? .list : mode
    }

    /// 새 화면으로 옮길 선택. 목록·아이콘·갤러리는 칸의 현재 폴더만 보여 주므로 그 폴더 바로 아래 항목만 남긴다.
    /// 컬럼 보기에서 폴더를 골라 그 폴더가 현재 폴더가 된 경우(고른 것이 현재 폴더 자신)는 아무것도 남지 않는다.
    public static func retainedSelection(_ selection: [URL], in folder: URL) -> [URL] {
        let folderKey = ItemListDiff.key(for: folder)
        return selection.filter { ItemListDiff.key(for: $0.deletingLastPathComponent()) == folderKey }
    }

    /// 컬럼 보기의 첫 컬럼. 홈 아래면 홈부터, 아니면 그 폴더가 든 볼륨의 맨 위(`/Volumes/이름` 또는 `/`)부터
    /// 보여 준다(Finder처럼 위쪽 폴더들이 왼쪽에 보이게). 홈 자신이나 볼륨 맨 위면 그 폴더다.
    public static func columnRoot(for folder: URL, home: URL) -> URL {
        let components = ColumnChain.components(folder)
        let homeComponents = ColumnChain.components(home)
        if components.count >= homeComponents.count, Array(components.prefix(homeComponents.count)) == homeComponents {
            return ColumnChain.normalized(home)
        }
        if components.count >= 3, components[1] == "Volumes" {
            return URL(fileURLWithPath: "/" + components[1...2].joined(separator: "/"), isDirectory: true)
        }
        return URL(fileURLWithPath: "/", isDirectory: true)
    }

    /// 아이콘 크기 단계(⌘+ / ⌘−). Finder 슬라이더의 눈금과 비슷하게 둔다.
    public static let iconSizeSteps: [Double] = [16, 24, 32, 48, 64, 96, 128, 176, 256, 384, 512]

    /// 다음(`larger`) 또는 이전 단계의 아이콘 크기. 끝이면 nil.
    public static func steppedIconSize(from size: Double, larger: Bool) -> Double? {
        if larger {
            return iconSizeSteps.first { $0 > size + 0.5 }
        }
        return iconSizeSteps.last { $0 < size - 0.5 }
    }
}

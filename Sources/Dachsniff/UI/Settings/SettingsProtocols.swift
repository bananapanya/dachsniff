import Foundation
import DachsniffCore

// 설정 창의 각 탭이 데이터와 동작을 받는 창구. 탭은 이 프로토콜만 알고, 실제 구현은 앱이 연결한다.
// 가짜 구현(`SettingsPreviewData`)으로도 창을 띄울 수 있다.

struct TerminalChoice: Equatable {
    var bundleID: String
    var name: String
}

/// "일반" 탭: 터미널 앱.
protocol TerminalSettingsControlling: AnyObject {
    var terminalBundleID: String { get set }
    /// 고를 수 있는 터미널(설치된 것).
    var availableTerminals: [TerminalChoice] { get }
}

/// "일반" 탭: 로그인 시 실행. 실제 구현은 `LaunchAtLoginService`.
protocol LaunchAtLoginControlling {
    var status: LaunchAtLoginStatus { get }
    /// 로그인 항목으로 쓸 수 없는 환경이면 이유.
    var environmentProblem: String? { get }
    func enable() throws
    func disable() throws
    func openSystemSettings()
}

extension LaunchAtLoginService: LaunchAtLoginControlling {}

/// "일반" 탭: 기본 파일 뷰어. 실제 구현은 `DefaultFileViewerService`.
protocol DefaultViewerControlling: AnyObject {
    var status: DefaultFileViewerStatus { get }
    func register() async throws
    func restore() async throws
}

/// 전체 디스크 접근 권한(처음 실행 안내). 실제 구현은 `FullDiskAccessService`.
protocol FullDiskAccessControlling {
    var isGranted: Bool { get }
    /// 시스템 설정의 전체 디스크 접근 권한 화면을 연다.
    func openSystemSettings()
}

extension FullDiskAccessService: FullDiskAccessControlling {}

/// "일반" 탭: 자동 업데이트. 실제 구현은 `UpdateService`.
protocol UpdateControlling: AnyObject {
    var isAutomatic: Bool { get set }
    /// 업데이트할 수 없는 실행이면 이유.
    var problem: String? { get }
    /// 준비된 버전이 있으면 설치, 확인 중에는 진행 상황을 연다.
    var buttonTitle: String { get }
    /// "현재 버전 {v}" 뒤에 결과. 예: "현재 버전 0.3.0 · 최신 버전".
    var statusText: String { get }
    /// 상태가 바뀌면 부른다. 탭이 보이는 동안 문구를 갱신한다.
    var onChange: (() -> Void)? { get set }
    func checkNow()
}

/// "단축키" 탭. 실제 구현은 `HotKeyController`.
protocol HotKeySettingsControlling: AnyObject {
    func combination(for action: HotKeyAction) -> KeyCombination?
    func assign(_ combination: KeyCombination?, to action: HotKeyAction) -> HotKeyAssignmentResult
}

extension HotKeyController: HotKeySettingsControlling {}

/// "검색" 탭. 색인 상태와 다시 만들기는 검색 엔진이 맡으므로 앱이 연결한다(`SearchSettingsBinding`).
protocol SearchSettingsControlling: AnyObject {
    /// 예: "색인됨: 1,234,567개 · 방금 갱신".
    var indexStatusText: String { get }
    /// 색인 상태가 바뀌면 부른다. 탭이 보이는 동안 문구를 갱신한다.
    var onIndexStatusChange: (() -> Void)? { get set }
    /// "외장 볼륨 색인": 시동 디스크가 아닌 로컬 볼륨을 색인한다.
    var indexesExternalVolumes: Bool { get set }
    /// "네트워크 볼륨 색인": 연결된 네트워크 볼륨을 색인한다.
    var indexesNetworkVolumes: Bool { get set }
    /// 색인에 든 볼륨. 예: "USB, NAS(색인 중 1,234개)". 없으면 nil.
    var indexedVolumesText: String? { get }
    var excludedFolders: [URL] { get }
    /// 목록을 고친 뒤 메인 스레드에서 `completion`을 부른다.
    func addExcludedFolders(_ folders: [URL], completion: @escaping () -> Void)
    func removeExcludedFolder(_ folder: URL)
    func rebuildIndex()
}

/// "모양" 탭의 외관·재질·테마. 실제 구현은 `ThemeManager`다.
protocol AppearanceSettingsControlling: AnyObject {
    var appearanceMode: AppearanceMode { get set }
    var material: ThemeMaterial { get set }
    var glass: GlassAppearance { get set }
    var themeID: ThemeID { get set }
}

extension ThemeManager: AppearanceSettingsControlling {}

/// 설정 창이 필요로 하는 것 전부.
struct SettingsEnvironment {
    var terminal: TerminalSettingsControlling
    var launchAtLogin: LaunchAtLoginControlling
    var defaultViewer: DefaultViewerControlling
    var hotKeys: HotKeySettingsControlling
    var search: SearchSettingsControlling
    var appearance: AppearanceSettingsControlling = ThemeManager.shared
    var fullDiskAccess: FullDiskAccessControlling = FullDiskAccessService()
    /// nil이면 업데이트 줄을 숨긴다.
    var updates: UpdateControlling?
    /// "Finder 대신 쓰기" 안내 창을 연다(일반 탭의 단추). nil이면 단추를 숨긴다.
    var showSetupAssistant: (() -> Void)?
}

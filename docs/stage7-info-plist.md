# 7단계 Info.plist 추가분과 연결 방법

`Resources/Info.plist`는 건드리지 않았다. 아래를 `<dict>` 안에 추가한다.

## Info.plist

```xml
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>폴더</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.folder</string>
                <string>public.volume</string>
            </array>
        </dict>
    </array>
```

- `public.folder`: 폴더 열기 요청(`NSWorkspace.open(folderURL)`, `open 폴더`, 다른 앱의 "폴더 열기")이 FinderPlus로 올 수 있게 하고,
  `NSWorkspace.setDefaultApplication(at:toOpen:)`으로 기본 앱을 지정할 수 있는 조건이 된다.
  이 선언이 없으면 `DefaultFileViewerService.register()`의 폴더 기본 앱 지정이 실패할 가능성이 크다(확인하지 못했다).
- `public.volume`: 볼륨(마운트 지점)을 열 때. `public.volume`은 `public.folder`에 적합하지만 별도로 적어 두는 편이 안전하다.
- `LSHandlerRank`는 `Alternate`(열기 방식 목록에만 나옴)로 둔다. `Default`/`Owner`로 두면 설치만 해도 폴더 기본 앱이 바뀔 수 있어
  "등록은 사용자가 설정 창에서 직접"이라는 원칙에 어긋난다. 지정은 설정 창의 등록 단추만 한다.
- 이 환경에서는 실제 `.app`으로 등록해 보지 못했다. 번들을 다시 만든 뒤 LS 데이터베이스가 낡아 있으면 다음으로 갱신한다.
  `/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f build/FinderPlus.app`

### 넣지 않는 것

- `CFBundleURLTypes`(`file:` 스킴): 필요 없다. Launch Services는 `file:` URL을 스킴이 아니라 콘텐츠 타입으로 라우팅한다.
  `file` 스킴을 가로채려 하면 일반 파일 열기까지 영향을 줄 수 있어 넣지 않는다.
- `NSAppleScriptEnabled`, `NSAppleEventsUsageDescription`: 받는 쪽에는 필요 없다(Apple 이벤트를 보내는 쪽에 필요한 권한이다).
- 로그인 시 실행(`SMAppService.mainApp`)은 plist 항목이 없다. 서명된 `.app`이 /Applications 같은 고정 위치에 있어야 한다.

## 코드 연결 (AppDelegate)

```swift
private let openRequests = OpenRequestHandler()          // 계속 들고 있어야 한다
private var hotKeys: HotKeyController!
private var settingsWindow: SettingsWindowController?

func applicationWillFinishLaunching(_ notification: Notification) {
    openRequests.onRequest = { [weak self] request in /* .openFolder(url) 새 탭/창, .reveal(folder:selecting:) 열고 선택 */ }
    openRequests.install()               // "Finder에서 보기"(misc/mvis) 이벤트
}

func application(_ application: NSApplication, open urls: [URL]) {
    openRequests.handle(openingURLs: urls)   // 폴더 열기(odoc)
}

// didFinishLaunching
hotKeys = HotKeyController(store: HotKeySettingsStore(defaults: AppStorage.defaults))
hotKeys.setHandler(.bringToFront) { /* 앞으로 가져오기, 창이 없으면 새 창 */ }
hotKeys.setHandler(.quickSearch)  { /* 퀵서치 창 */ }
let failures = hotKeys.applyStoredCombinations()         // 등록하지 못한 동작과 이유

// 메뉴 "설정…"(⌘,) → 이 메서드
@objc func showSettings(_ sender: Any?) {
    if settingsWindow == nil {
        settingsWindow = SettingsWindowController(environment: SettingsEnvironment(
            terminal: DefaultsTerminalSettings(),
            launchAtLogin: LaunchAtLoginService(),
            defaultViewer: DefaultFileViewerService(),
            hotKeys: hotKeys,
            search: SearchSettingsBinding(
                store: SearchSettingsStore(defaults: AppStorage.defaults),
                indexStatusText: { /* 검색 엔진의 상태 문구 */ "" },
                rebuildIndex: { /* 색인 다시 만들기 */ })))
    }
    settingsWindow?.show()
}

func applicationWillTerminate(_ notification: Notification) {
    hotKeys.unregisterAll()
}
```

스냅샷 모드(`DebugSnapshot.isActive`)에서는 `applyStoredCombinations()`와 `OpenRequestHandler.install()`을 부르지 않도록 한다
(전역 단축키를 잡거나 시스템 이벤트를 받지 않기 위해). 설정 창 미리보기는 `SettingsPreviewData.environment()`.

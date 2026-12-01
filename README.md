# Dachsniff

Finder 대체를 목표로 하는 macOS 파일 매니저. Swift + AppKit, macOS 13 이상.

## 빌드와 실행

```bash
bash Scripts/build-app.sh        # build/Dachsniff.app 생성 (release). Info.plist의 폴더 문서 형식을 확인한다
open build/Dachsniff.app
```

- `bash Scripts/build-app.sh release --register`: 만든 번들을 Launch Services에 다시 알린다(Info.plist를 바꾼 뒤). 폴더 기본 앱은 바꾸지 않는다.
- `SIGN_IDENTITY="Developer ID Application: …" bash Scripts/build-app.sh`: 배포용 인증서로 서명한다(없으면 임시 서명).
  로그인 시 실행과 기본 파일 뷰어는 서명된 앱이 `/Applications`에 있어야 안정적으로 동작한다("Finder 대신 쓰기").
- `bash Scripts/build-app.sh release --notarize`: 다른 Mac에 줄 배포용 빌드. 아래 "배포" 참고.
- Xcode에서 열려면 `open Package.swift`
- 단위 테스트: `swift test` (Swift Testing을 쓰므로 Xcode 없이도 실행된다)
- 임시(ad-hoc) 서명이라 다시 빌드하면 문서/데스크탑/다운로드 폴더 접근 권한을 다시 물을 수 있다.
- 퀵서치 색인은 디스크 전체를 읽으므로 **전체 디스크 접근 권한**이 있어야 빠짐없이 찾는다
  (시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한에 Dachsniff 추가). 없으면 보호된 폴더(메일, 사파리 등)를
  건너뛰고, 퀵서치 창 상태 줄에 "읽지 못한 폴더 n개"와 설정 바로가기가 보인다. 다시 빌드하면 권한을 다시 줘야 할 수 있다.

## 구조

| 위치 | 책임 |
|---|---|
| `Sources/DachsniffCore` | UI와 무관한 모델·로직 (테스트 대상) |
| `FileItem` | 항목 스냅샷 |
| `DirectoryLoader` | 디렉터리 한 단계 읽기 |
| `FileItemSorter` | 정렬 (폴더 우선) |
| `NavigationHistory` | 뒤로/앞으로 이력 |
| `PathResolver` | 입력 경로 검증·변환 |
| `PaneLayout` (`Pane`, `PaneSplit`, `PaneNode`, `PaneTab`) | 창 하나의 N분할 트리, 칸마다의 탭, 활성 칸, 분할 비율. 탭을 칸 내용 영역에 놓기(`+TabDrop`), 창 사이 탭 주고받기(`+Transfer`: 같은 id로 떼기·넣기) |
| `WorkspaceState`, `WindowState`, `PaneLayoutStore` | 모든 창의 배치·사이드바·창 위치 저장/복원, 사라진 폴더는 홈으로 |
| `PaneGeometry` | 분할 비율 ↔ 포인트, 탭을 놓을 위치 계산 |
| `PaneDropZone` | 탭을 칸 내용 영역에 끌어 놓을 자리(가장 가까운 변의 바깥 28% 띠면 그쪽, 아니면 가운데)와 표시할 사각형 |
| `TearOffPlacement` | 창 밖으로 떼어 낸 창의 위치(잡은 탭이 커서 아래, 화면의 보이는 영역 안으로) |
| `FavoritesStore` | 즐겨찾기 저장/복원 |
| `VolumeLister`, `VolumeInfo` | 마운트된 볼륨 목록 |
| `ColumnLayout` | 목록 컬럼 표시·순서·너비·정렬(보기 설정의 `listColumns`) |
| `ColumnLayoutStore` | 2단계의 전역 목록 컬럼 저장. 이제는 첫 실행 때 보기 기본값으로 한 번 옮겨 오는 데만 쓴다 |
| `ViewSettings` (`ViewMode`, `Grouping`) | 폴더 하나의 보기 설정: 보기 방식, 정렬, 그룹, 아이콘·글자 크기, 미리보기, 목록 컬럼 |
| `ViewModeStore` | 폴더별 보기 기억(`view-settings.json`): 폴더마다의 설정과 전역 기본값, 오래 쓰지 않은 기억부터 버림 |
| `ViewModeSwitch` | 보기 방식 전환의 결정: 실제로 띄울 화면(컬럼의 검색 결과는 목록), 옮길 선택, 컬럼 줄의 시작, 아이콘 크기 단계 |
| `ItemGrouper`, `SectionedRows` | 종류·날짜·크기로 묶기(구간과 순서), 목록의 머리글 줄 |
| `ItemListDiff`, `ItemListPatch`, `RowChanges` | 실시간 갱신: 다시 읽은 목록의 차이, 바뀐 이름만 고치기, 행 단위로 지우고 끼울 수 있는지 |
| `DirectoryWatcher` (`DirectoryWatchCenter`) | FSEvents로 폴더 바로 아래의 변경 알림(스트림 하나를 나눠 씀, 몰린 변경은 모아서) |
| `ColumnChain` | 컬럼 보기의 컬럼 줄 계산(첫 컬럼, 다시 쓸 컬럼) |
| `PathCompleter`, `PathCompletionState` | 경로 자동완성 후보와 키 입력 규칙(Tab, ↑↓, Return, Esc) |
| `FileOperations/` (`FileOperationQueue`, `FileOperation`, `FileUndoStack`, `FileConflict`) | 파일 작업 엔진: 복사·이동·이름 변경·새 폴더·복제·가상본·압축·휴지통, 볼륨별 큐, 진행률, 충돌, 실행 취소/복귀 |
| `RenameValidator`, `FinderNaming` | 이름 검사(쓸 수 없는 이름, 확장자 변경 확인), Finder식 이름("복사본", "무제 폴더", "가상본") |
| `TransferIntent`, `FileDropPlanner` | 끌어 놓기·붙여넣기가 복사인지 이동인지(같은 볼륨 이동, ⌥ 복사, ⌘ 이동), 놓을 수 없는 곳 |
| `CutMarker`, `PastePlanner` | 잘라내기 표시(클립보드 변경 번호에 묶임)와 붙여넣기 판정 |
| `FileOperationResult+Summary` | 작업이 바꾼 폴더(목록 다시 읽기), 실패 요약 문구 |
| `QuickSearchEngine` (`FileIndex`, `IndexBuilder`, `IndexUpdater`, `IndexSnapshot`, `IndexSearcher`, `FileEventStream`) | 퀵서치 파일명 색인: 병렬 최초 색인, FSEvents 반영, 스냅샷 저장·재생, 멀티스레드 검색(`SearchQuery`) |
| `BrowserStatusText` | 상태 줄 문구: 항목 수·선택과 크기(폴더 전체 또는 고른 항목의 합), 볼륨 이름과 남은 공간 |
| `FolderSizeTable` | 색인으로 센 폴더 크기: 색인을 한 번 훑어 모든 폴더의 디스크 사용량(할당 크기) 합, 목록 항목에 채우기 |
| `SpotlightQueryString` | 검색어 → Spotlight 질의(이름, 내용 포함, 와일드카드, 따옴표) |
| `PaneSearchRequest`, `SearchResultSet`, `PaneSearchStatusText` | 칸 안 검색: 어디에 물을지(색인 병합 여부, 태그로 찾기), 결과 합치기(경로 중복 제거·상한), 상태 줄 문구와 결과 위치 |
| `FileInfo`, `FileInfoLoader`, `FileAttributeEditor`, `InfoText`, `PosixPermissions` | 정보 가져오기: 항목·여러 항목 요약 정보, 잠금·숨김·확장자·설명·권한 바꾸기, 표시 문구 |
| `FinderTag`, `TagService`, `TagSelection`, `TagCatalog`, `CustomTagStore` | Finder 태그(xattr) 읽기·쓰기, 여러 항목의 태그 상태, 사용자 태그 목록, 태그 점 색 |
| `CloudSyncReader`, `CloudSyncStatus` | iCloud 상태(최신·내려받는 중·올리는 중·자리 표시자·오류)와 지금 다운로드·다운로드 항목 제거 |
| `ItemDecorationLoader`, `DecorationRequestQueue` | 행 장식(태그·iCloud)을 한 번에 읽기, 보이는 항목만 묶음으로 읽는 예약표 |
| `SystemIntegration/` (`OpenWithAppList`, `ServerAddress`, `RecentServersStore`, `ServerMountMatcher`, `VolumeEject`, `VolumeEjectTarget`, `GoDestination`, `FileMenuPlan`) | 다음으로 열기 앱 목록, 서버 주소·최근 서버·마운트 대응, 꺼낼 수 있는 볼륨과 ⌘E 대상, 이동 메뉴 목적지, 문맥·파일 메뉴의 iCloud·꺼내기 줄 |
| `OpenRequest` (`OpenRequestParser`) | 다른 앱이 보낸 폴더 열기·"Finder에서 보기"를 요청으로 바꾸기 |
| `HotKeyAction`, `KeyCombination`, `HotKeySettingsStore` | 전역 단축키 동작·조합·저장(기본값 없음) |
| `DefaultFileViewerManager` | 기본 파일 뷰어(`NSFileViewer`, 폴더 기본 앱) 등록·복원과 이전 값 기억 |
| `SearchSettingsStore`, `IndexStatusText` | 퀵서치 제외 폴더(설정 창과 색인이 같이 쓰는 저장소 하나, 4단계 키에서 옮김), 색인 상태 문구 |
| `WorkspaceState.lastClosedWindow` | 마지막으로 닫은 창(창이 없을 때 다시 열기, 다음 실행 때 복원) |
| `Theme/` (`ThemeID`, `AppearanceMode`, `ThemePalette`, `ThemeRole`, `RGBAColor`, `ThemeSettingsStore`) | 여덟 가지 테마와 외관(시스템·라이트·다크), 역할별 라이트·다크 색, 대비 계산, 설정 저장(모르는 값은 기본) |
| `Sources/Dachsniff/App` | 앱 시작, 메인 메뉴 |
| `WorkspaceCoordinator` | 창 복원, 새 창, 상태 저장(변경 시 모아서, 종료 시), 마지막으로 닫은 창 다시 열기, 퀵서치·열기 요청·서버 연결의 폴더를 맨 앞 창에 열기, 해제된 볼륨을 보던 탭을 홈으로(`+Requests`), 창 사이 탭 옮기기·새 창으로 떼어 내기(`+TabTransfer`) |
| `AppCommandRouter` | 앱 전체 명령: 열기 요청(폴더 열기·Finder에서 보기, 준비 전 요청은 모아 둠), 다시 열기(Dock·활성화·전역 단축키), 전역 단축키, 설정 창, 서버에 연결 |
| `MainMenuBuilder` (`+FileGo`), `FileMenuController` | 메인 메뉴. 파일 메뉴의 다음으로 열기·공유·태그는 메뉴가 열릴 때 활성 칸의 선택으로 채운다 |
| `Sources/Dachsniff/Services` | 설정, 외부 앱 실행, Quick Look, 볼륨 감시(`VolumeMonitor`), 퀵서치 색인, Spotlight |
| `FileOperationCoordinator` | 앱에 하나인 작업 큐·실행 취소 목록. 작업 뒤 열린 탭 다시 읽기, 실패 알림, 충돌 대화상자 연결 지점(`conflictPresenter`), 진행률 창이 관찰할 `queue` |
| `PasteboardService` | 파일 오려두기·복사하기·붙여넣기. Finder와 같은 클립보드 형식, 잘라낸 항목 표시 |
| `FolderViewSettings` | 앱에 하나인 폴더별 보기 기억(`ViewModeStore`). 바뀌면 같은 폴더를 보는 탭에 알림, 잇따르는 변경은 모아서 저장 |
| `FolderWatchController` | 탐색 화면 하나가 보는 폴더들(컬럼 보기면 모든 컬럼)의 `DirectoryWatcher` |
| `ThumbnailCache` | Quick Look 썸네일 생성과 메모리 캐시. 아이콘·갤러리·미리보기 컬럼·미리보기 패널이 같이 쓴다 |
| `SearchIndexService`, `SearchIndexSettings` | 앱에 하나인 퀵서치 색인: 실행 뒤 백그라운드 시작, 종료 시 저장, 다시 만들기, 상태 관찰, 제외 폴더 |
| `FolderSizeService` | 앱에 하나인 폴더 크기 표(`SearchIndexService.folderSizes`): 색인이 바뀌면 몇 초 안에 백그라운드에서 다시 세고 탐색 화면에 알림 |
| `SpotlightSearch` | `NSMetadataQuery`로 이름·내용·태그 검색(폴더 아래 또는 이 Mac), 찾는 대로 묶음 전달 |
| `TagCenter`, `InfoWindowPresenter` | 태그 읽기·쓰기 창구(바뀌면 알림), 정보 창·요약 창 띄우기(속성이 바뀌면 알림) |
| `OpenWithMenu`, `ShareMenu`, `SystemServices`, `FileServicesProvider` | 다음으로 열기·공유 하위 메뉴와 공유 선택기, 앱 메뉴의 서비스 메뉴와 선택한 파일 내주기 |
| `VolumeEjector`, `VolumeEjectCommand`, `ServerConnector` | 볼륨 꺼내기(실패하면 한국어 설명), 서버 주소 열기와 마운트 기다리기 |
| `OpenRequestHandler`, `HotKeyController` (`GlobalHotKey`), `LaunchAtLoginService`, `DefaultFileViewerService` | 열기 요청 받기, 전역 단축키 등록, 로그인 시 실행, 기본 파일 뷰어 |
| `Sources/Dachsniff/UI` | 창, 사이드바, 칸, 탭, 탐색 화면, 보기 방식 화면, 경로 바, 검색 막대, 퀵서치 창 |
| `BrowserWindowController` | 창 하나의 `PaneLayout`을 갖고 바꾸는 곳. 탭·분할 메뉴 명령, 활성 칸 추적, 탐색 화면 만들기·연결(`+Browsers`), 탭 끌어 놓기와 창 사이 주고받기(`+TabTransfer`), 탭 문맥 메뉴(`+TabMenu`) |
| `WindowSplitViewController` | 사이드바(접기·너비 조절)와 칸 영역의 분할 |
| `SidebarViewController` | 사이드바(즐겨찾기·위치) 표시와 선택 |
| `PaneAreaViewController` | 분할 트리를 중첩 분할 뷰로 그림. 탭 id별 탐색 화면을 살려 둠 |
| `PaneSplitView` | 분할 노드 하나. 비율대로 배치, 구분선 끌기를 모델에 알림 |
| `PaneViewController` | 칸 하나: 탭 막대 + 선택된 탭의 탐색 화면 |
| `PaneContentDropView`, `PaneDropOverlayView` | 칸 내용 영역: 끌어 온 탭의 놓을 자리 표시(반투명 강조색, 흐려지며 나타나고 자리 사이를 미끄러짐)와 받기. 탭 형식만 받고 파일 끌기는 안쪽 화면이 받는다 |
| `TabBarView`, `TabItemView` (`+Drag`), `TabShape`, `TabDropIndicatorView` | 탭 막대와 탭: 선택, 닫기, 문맥 메뉴, 끌어서 순서 바꾸기·다른 칸·다른 창으로 옮기기. 선택된 탭은 둥근 모양으로 아래 줄과 이어지고, 칸이 여럿이면 활성 칸에 강조색 띠, 탭 추가·닫기·순서 바꾸기와 놓을 자리 표시는 짧게 움직인다 |
| `TabDragSession` | 받는 곳 없이 끝난 탭 끌기: 탐색 창 밖이면 새 창으로 떼어 내기(Esc 취소는 무시) |
| `BrowserViewController` | 탐색 화면 하나(경로 바 + 보기 방식 화면 + 상태). 탭 하나가 이 컨트롤러 하나. 화면과는 `PaneContentView`로만 이야기한다 |
| `BrowserViewController+ViewMode`, `+ViewMenu`, `+Loading` | 보기 방식 전환·폴더별 보기 기억 적용, 보기 메뉴 명령과 검사, 폴더 읽기와 실시간 갱신 |
| `BrowserStatusBar` | 맨 아래 줄: 왼쪽은 항목 수·선택·크기, 오른쪽은 볼륨과 남은 공간(백그라운드에서 읽음) |
| `BrowserToolbar` (`BrowserToolbarView`, `ViewModeSwitcher`, `ViewModeMenuButton`, `ToolbarButton`) | 위쪽 줄: 뒤로·앞으로·위로, 경로 바, 보기 방식 단추, 공유, 터미널. 좁은 칸에서는 터미널 → 공유를 숨기고 보기 방식을 메뉴 단추 하나로 접어 경로 바 자리를 지킨다 |
| `BrowserContentController` | 내용 영역: 지금 보기 방식의 화면 하나(옛 화면은 버림)와 오른쪽 미리보기 패널(접기·너비 조절) |
| `FileBrowsingView`, `PaneContentView`, `ColumnNavigatingView` | 모든 보기 방식의 계약(열기·선택·Quick Look, 설정 적용, 상태를 지키는 갱신, 이름 변경), 컬럼 보기의 탐색 계약 |
| `FileItemInteractions` | 모든 보기 방식이 같이 쓰는 끌기·놓기 판정(`FileDropPlanner`), 그 자리 이름 변경, 잘라내기 표시 |
| `FileListViewController`, `FileListColumns` | 목록 보기: 컬럼 구성, 그룹 머리글 줄, 행 단위 갱신, 끌어 놓기(`+DragDrop`) |
| `FileCollectionController` (`IconViewController`, `GalleryViewController`) | 아이콘·갤러리 보기: 격자·필름 띠, 썸네일, 키보드, 이름 칸 위 입력란으로 이름 변경, 끌어 놓기 |
| `ColumnViewController` (`BrowserColumn`) | 컬럼 보기: 컬럼 줄, 미리보기 컬럼, ←→, 컬럼마다 다시 읽기, 끌어 놓기·이름 변경 |
| `PreviewPaneViewController` | 미리보기 패널: Quick Look·큰 썸네일, 정보, 폴더 크기 계산 |
| `ViewOptionsPanelController`, `ViewOptionsCoordinator` | 보기 옵션 패널(⌘J)과, 그 패널을 활성 칸의 폴더 설정에 묶기 |
| `PathCompletionController` (`PathCompletionPopup`) | 경로 바 입력의 자동완성 목록 |
| `FileRenameController` | 그 자리 이름 변경(확장자 뺀 선택, 검사, 확인, Esc 취소). 모든 보기 방식이 같이 쓴다 |
| `BrowserViewController+FileCommands` | 파일·편집·문맥 메뉴의 파일 작업 명령과 메뉴 검사 |
| `FileDragSupport` | 목록·탭·사이드바가 같이 쓰는 파일 끌어 놓기 판정과 커서 표시 |
| `FileOperationErrorPresenter` | 작업 실패를 시트로 알림(엔진의 한국어 메시지) |
| `QuickSearchWindowController` (`QuickSearchViewController`, `QuickSearchResultsView`, `QuickSearchFilterBar`, `QuickSearchStatusBar`) | 퀵서치 창: 입력할 때마다 색인 검색, 종류·정렬, 색인 상태와 권한 안내, 열기·탐색 창에서 보기 |
| `SearchBarView`, `PaneSearchController`, `BrowserViewController+Search` | 칸 안 검색(⌘F): 막대, Spotlight와 색인 결과 합치기, 결과 모드의 목록·상태 줄·명령, 사이드바 태그로 찾기 |
| `FileContextMenu` | 항목 문맥 메뉴(모든 보기 방식): 열릴 때마다 대상에 맞춰 다음으로 열기·공유·태그·iCloud·꺼내기를 채운다 |
| `BrowserViewController+SystemCommands` | 정보 가져오기, iCloud 내려받기·비우기, 꺼내기, 공유 단추, 이동 메뉴 목적지, 서비스 메뉴에 선택 내주기 |
| `ItemDecorationController`, `FileNameCellView`, `IconDecorationViews` | 칸 하나의 태그 점·iCloud 배지: 보이는 항목만 백그라운드에서 읽고 태그·속성 알림과 실시간 갱신에 다시 읽기, 목록·컬럼 이름 칸 끝과 아이콘 이름 첫 줄 앞뒤, 갤러리 정보 줄 |
| `SidebarViewController` (`+Menu`, `+Tags`) | 사이드바 문맥 메뉴와 꺼내기 단추, "태그" 묶음(색 태그 + 사용자 태그) |
| `InfoWindowController`, `InfoSummaryWindowController`, `TagEditorPresenter`, `TagMenuSection`, `TagDotsView`, `CloudStatusBadgeView` | 정보 창·요약 창, 태그 편집, 메뉴의 태그 점 줄, 태그 점·iCloud 배지 그리기 |
| `ConnectToServerPanelController` | 서버에 연결(⌘K) 대화상자, 최근 서버 |
| `Settings/` (`SettingsWindowController`, `SettingsBindings`) | 설정 창(⌘,): 일반(터미널, 로그인 시 실행, 기본 파일 뷰어), 모양(외관, 테마 견본 `ThemeSwatchCard`), 단축키(전역), 검색(색인 상태, 제외 폴더, 다시 만들기) |
| `Theme/` (`ThemeManager`, `Theme`, `ThemeMenu`, `ThemedTableRowView`, `SidebarBackgroundView`) | 앱에 하나인 테마: 외관 적용, 역할별 동적 색(`Theme.accent` 등), 바꾸면 열린 창을 모두 다시 그림, 보기 메뉴의 테마·모양, 목록·컬럼의 선택 강조와 줄무늬, 사이드바 재질과 바탕색 |

모델이 유일한 원본이다. 사용자 동작은 `BrowserWindowController.update`로 `PaneLayout`을 바꾸고, 칸 영역은 바뀐 레이아웃과 지금 뷰를 id로 맞춰 바뀐 곳만 다시 그린다.

## 테마

설정(⌘,) > 모양, 또는 보기 메뉴 > 테마·모양에서 바꾼다. 바꾸면 열린 창이 모두 바로 바뀐다.

- 모양: 시스템(macOS 설정을 따름)·라이트·다크.
- 테마: 기본(macOS 색과 반투명 사이드바), 닥스(크림·캐러멜 / 짙은 갈색·에스프레소), 흑연(중립 회색, 강철색 강조), 숲(세이지·이끼), 서리(청회색, 서리 낀 파랑).
- 빈티지 레트로는 크림색 종이와 민트색 사이드바를 쓰고, 다크에서는 월넛색과 짙은 청록색을 쓴다. 탭 막대에는 가는 이중선을 넣었다.
- 아이리스는 라이트의 연보라와 다크의 짙은 자두색을 짝지었다.
- 글라스는 유백색과 남청색 바탕에 반투명 사이드바를 쓴다. 경로 바에는 macOS 26 이상에서 Liquid Glass를, 이전 버전에서는 흐림 재질을 적용한다. macOS의 ‘투명도 감소’를 켜면 불투명해진다.

테마마다 탭 막대·위쪽 줄·목록·사이드바 바탕과 구분선, 강조색(활성 탭, 놓을 자리, 선택)이 라이트·다크 두 벌씩 있다.

## 단축키

| 동작 | 키 |
|---|---|
| 열기 | Return, 더블클릭, ⌘↓ |
| 새 탭에서 열기 (폴더) | ⌘-더블클릭, 문맥 메뉴 |
| 오른쪽 분할에서 열기 (폴더) | 문맥 메뉴, 파일 메뉴 |
| 상위 폴더 | ⌘↑ |
| 뒤로 / 앞으로 | Delete 또는 ⌘[ / ⌘] |
| 경로 입력 | ⌘L, 경로 바의 빈 곳 클릭 |
| 경로 자동완성: 채우기 / 후보 고르기 / 목록 닫기 | Tab / ↑↓ / Esc (한 번 더 Esc는 입력 취소) |
| 아이콘 / 목록 / 컬럼 / 갤러리 보기 | ⌘1 / ⌘2 / ⌘3 / ⌘4, 위쪽 줄의 보기 방식 단추 |
| 미리보기 보기/가리기 (컬럼 보기는 미리보기 컬럼) | ⇧⌘P |
| 아이콘 크게 / 작게 (아이콘 보기) | ⌘+ / ⌘−, 트랙패드 확대·축소 |
| 보기 옵션 보기/가리기 | ⌘J |
| 정렬 기준·그룹 | 보기 메뉴 |
| 컬럼 보기: 앞 컬럼 / 고른 폴더 안으로 | ← / → |
| 훑어보기 | Space, ⌘Y |
| 여기서 터미널 열기 | ⌥⌘T |
| 경로 복사 | ⌥⌘C |
| 숨김 파일 보기 | ⇧⌘. |
| 새로 고침 | ⌘R |
| 홈 | ⇧⌘H |
| 즐겨찾기에 추가 (선택한 폴더, 없으면 현재 폴더) | ⌃⌘T |
| 사이드바 가리기/보기 | ⌃⌘S |
| 새 윈도우 | ⌘N |
| 새 탭 (현재 폴더) | ⌘T, 탭 막대의 + 또는 빈 곳 두 번 클릭 |
| 탭 닫기 (마지막 탭이면 칸, 마지막 칸이면 창을 닫음) | ⌘W, 탭의 × 또는 가운데 단추 클릭 |
| 윈도우 닫기 | ⇧⌘W |
| 다음 탭 / 이전 탭 | ⌃Tab / ⌃⇧Tab |
| 탭 1–8 / 마지막 탭 | ⌥⌘1–⌥⌘8 / ⌥⌘9 |
| 오른쪽으로 분할 / 아래로 분할 | ⌘\\ / ⌥⌘\\ |
| 칸 닫기 | ⌃⌘W |
| 다음 칸 / 이전 칸 | ⌥⌘→ / ⌥⌘← |
| 칸 크기 균등하게 | ⌥⌘= |
| 탭을 분할해 옮기기 | 탭을 칸 내용 영역의 가장자리로 끌기, 탭 문맥 메뉴(오른쪽·아래) |
| 탭을 새 창으로 옮기기 (창의 탭이 둘 이상일 때) | 윈도우 메뉴, 탭 문맥 메뉴, 탭을 창 밖으로 끌기 |
| 새 폴더 (만든 뒤 바로 이름 변경) | ⇧⌘N, 문맥 메뉴 |
| 이름 변경 | F2, 이미 선택된 이름을 천천히 다시 클릭, 문맥 메뉴 (Return은 열기) |
| 복제 | ⌘D |
| 가상본 만들기 | ⌃⌘A |
| 압축 | 파일 메뉴, 문맥 메뉴 |
| 휴지통으로 이동 | ⌘⌫ |
| 실행 취소 / 실행 복귀 (파일 작업, 예: "이동 실행 취소") | ⌘Z / ⇧⌘Z |
| 오려두기 / 복사하기 / 붙여넣기 (파일) | ⌘X / ⌘C / ⌘V |
| 항목을 여기로 이동 | ⌥⌘V |
| 찾기 (칸 안 Spotlight 검색, 검색 필드로 가기) | ⌘F |
| 검색 닫기 (폴더 목록과 그 전 선택으로) | Esc(검색어가 비었을 때·목록에서), 막대의 ×, 뒤로 |
| 상위 폴더에서 보기 (검색 결과) | ⇧⌘R, 문맥 메뉴 |
| 퀵서치 창 띄우기/닫기 | ⌥⌘F |
| 퀵서치: 열기 (폴더는 활성 칸에서) / 탐색 창에서 보기 | Return / ⌘Return |
| 퀵서치: 결과 옮기기 / 훑어보기 / 경로 복사 / 닫기 | ↑↓ / ⌘Y(목록에서는 Space) / ⌘C / Esc, ⌘W |
| 퀵서치 색인 다시 만들기 | Dachsniff 메뉴, 설정의 검색 탭 |
| 설정 | ⌘, |
| 정보 가져오기 / 요약 정보 가져오기 | ⌘I / ⌃⌘I (파일 메뉴에서 ⌃를 누르면 보임), 문맥 메뉴 |
| 다음으로 열기, 공유, 태그 | 파일 메뉴, 문맥 메뉴, 위쪽 줄의 공유 단추 |
| 꺼내기 | ⌘E(고른 볼륨, 없으면 지금 폴더의 볼륨), 사이드바의 꺼내기 단추·문맥 메뉴 |
| 지금 다운로드 / 다운로드 항목 제거 (iCloud) | 문맥 메뉴(해당될 때만) |
| 문서 / 데스크탑 / 다운로드 | ⇧⌘O / ⇧⌘D / ⌥⌘L |
| 컴퓨터(/Volumes) / iCloud Drive | ⇧⌘C / ⇧⌘I |
| 응용 프로그램 / 유틸리티 | ⇧⌘A / ⇧⌘U |
| 폴더로 이동 (경로 입력란, 자동완성) | ⇧⌘G (⌘L과 같다) |
| 서버에 연결 | ⌘K |
| 전역: Dachsniff 불러오기 / 퀵서치 | 기본값 없음. 설정 > 단축키에서 정한다 |

단축키 결정(6·7단계). Finder를 따르되 이 앱이 이미 쓰는 단축키는 지켰다:

- Finder와 같게 새로 붙인 것: ⌘I, ⌃⌘I, ⌘E, ⌘K, ⌘,, ⇧⌘O, ⇧⌘D, ⌥⌘L, ⇧⌘C, ⇧⌘I, ⇧⌘A, ⇧⌘U, ⇧⌘G. 기존 단축키와 겹치는 것이 없다.
- ⇧⌘R: Finder는 AirDrop이지만 이 앱은 3·4단계부터 "상위 폴더에서 보기"다. 그대로 두고 AirDrop은 공유 메뉴·공유 단추에서 한다.
- ⇧⌘H(홈), ⌘[ / ⌘] / ⌘↑: 원래 Finder와 같다.
- ⇧⌘G는 Finder처럼 "폴더로 이동"이고 별도 창 대신 경로 바의 자동완성 입력란을 연다(⌘L과 같은 동작, ⌘L도 그대로 둔다).
- 넣지 않은 이동 목적지: 최근 사용(⇧⌘F), 네트워크(⇧⌘K), 공유 폴더(⇧⌘S), 최근 사용한 폴더. 단축키는 비워 둔다.
- 전역 단축키는 기본값이 없다. 다른 앱과 겹치면 등록하지 않고 설정 창에 이유를 보인다.

탭은 끌어서 순서를 바꾸고, 다른 칸이나 다른 창의 탭 막대에 놓으면 그 자리로 옮긴다. 칸의 내용 영역(탭 막대 아래)으로 끌면
놓을 자리가 반투명하게 보인다. 가장자리(가장 가까운 변의 바깥 28% 띠)에 놓으면 그쪽 절반에 새 칸을 만들어 탭을 옮기고(VS Code와 같다),
가운데에 놓으면 그 칸의 끝으로 옮긴다. 자기 칸의 가운데나, 칸의 유일한 탭을 자기 칸에 놓는 것처럼 바뀌는 것이 없으면 표시하지 않는다.
탐색 창 밖에서 놓으면 그 탭만 가진 새 창이 된다(원래 창 크기, 잡은 탭이 커서 아래). 창의 탭이 하나뿐이면 그 창이 그 자리로 옮겨 간다.
탐색 창 안의 받지 않는 곳에 놓거나 Esc로 취소하면 아무 일도 없다. 옮긴 탭은 이력·선택·스크롤 위치·보기 방식이 그대로이고,
마지막 탭을 내준 창은 닫힌다. 탭을 오른쪽 클릭하면 탭 닫기, 다른 탭 닫기(같은 칸), 새 창으로 옮기기, 오른쪽·아래로 분할해 옮기기가 있다.
칸 사이 구분선은 끌어서 크기를 바꾼다.

창에는 따로 된 제목 줄이 없다. 사이드바가 창 맨 위까지 오고, 맨 위 칸들의 탭 막대가 제목 줄 자리에 있다. 탭 막대의 빈 곳을 끌면
창이 움직이고, 두 번 누르면 새 탭이다. 사이드바를 접으면 맨 왼쪽 탭 막대는 창 단추만큼 비켜 선다. 창 제목(지금 폴더 이름)은
윈도우 메뉴와 Mission Control에 쓰인다.

칸 맨 아래 상태 줄: 왼쪽은 "17개 항목 · 658GB"(폴더 전체 크기, 색인 기준) 또는 "17개 중 2개 선택 · 1.2GB"(고른 항목의 합,
크기를 모르는 항목이 섞이면 합은 빠짐), 오른쪽은 "Macintosh HD · 227GB 사용 가능". 폴더 크기는 숨김 파일까지 센다.

파일 작업:

- 편집 메뉴의 ⌘X/⌘C/⌘V/⌘Z는 경로·이름 입력란을 편집하는 중이면 글자 편집, 아니면 파일 작업이다.
- 클립보드는 Finder와 같은 형식이라 Finder에서 복사한 파일을 여기에, 여기서 복사한 파일을 Finder에 붙여넣을 수 있다.
  ⌘X로 잘라낸 항목은 흐리게 보이고, 붙여넣으면 옮겨진다. 그 사이 클립보드가 바뀌면 잘라내기는 취소된다.
- 이름 변경: 확장자를 뺀 이름이 선택된다. 쓸 수 없는 이름은 이유를 알리고, 확장자를 바꾸면 확인한다. Esc는 취소.
- 끌어 놓기: 목록에서 다른 칸·탭·사이드바·Finder·다른 앱으로 끌 수 있고, Finder·다른 앱에서 목록으로 끌어올 수 있다.
  폴더 행에 놓으면 그 폴더, 빈 곳에 놓으면 지금 폴더, 탭에 놓으면 그 탭의 폴더(잠시 머물면 그 탭이 열린다),
  사이드바의 즐겨찾기·볼륨 행 위에 놓으면 그 폴더로 들어간다. 즐겨찾기 사이에 놓으면 즐겨찾기에 추가한다.
  같은 볼륨이면 이동, 다른 볼륨이면 복사, ⌥는 복사, ⌘는 이동(Finder와 같다). Dock의 휴지통에 놓으면 휴지통으로 이동.
- 작업이 끝나면 그 폴더를 보여 주는 모든 탭이 다시 읽고, 결과 항목이 선택된다. 실패한 항목은 알림으로 보여 준다.
- 모든 작업은 앱 하나의 큐에서 돈다. 실행 취소는 어느 창에서 한 작업이든 마지막 작업을 되돌린다.

창 배치(분할, 탭의 폴더, 활성 칸, 크기, 사이드바, 창 위치)는 종료할 때 저장하고 다음 실행 때 복원한다.

검색:

- 칸 안 검색(⌘F): 경로 줄 아래에 막대가 내려온다. 범위는 "현재 폴더"(그 아래 전부) 또는 "이 Mac", "내용 포함"을 켜면 파일 내용도 찾는다.
  검색어가 있으면 목록이 폴더 대신 결과를 찾는 대로 보여 주고, 상태 줄에 "검색 중… n개", "n개 찾음"(상한 5000개에 닿으면 알림)과
  선택한 항목이 있는 곳("위치: 검색/프로젝트/자료")이 보인다. 이름 칸에 마우스를 올려도 위치가 보인다.
- 결과에서: 폴더를 열면 그 폴더로 가고 검색이 끝난다. 열기·훑어보기·파일 작업·경로 복사·Finder에서 보기는 결과 항목에 한다.
  붙여넣기·새 폴더·목록 빈 곳에 놓기는 "지금 폴더"가 없으므로 꺼진다(폴더 행에 놓기는 된다). 결과에서 복제·이름 변경한 항목은 결과에 붙어 선택되고,
  지우거나 옮긴 항목은 빠진다.
- 범위가 현재 폴더이고 이름만 찾을 때는 Spotlight와 함께 퀵서치 색인에서도 찾아 합친다(경로로 중복 제거). Spotlight가 그 폴더를
  색인하지 않거나(색인 꺼짐, 외장 볼륨) 느려도 결과가 바로 나온다. 와일드카드(`*.pdf`)와 내용 검색은 Spotlight만 한다.
- 검색 상태는 탭마다 따로다. 다른 폴더로 가면 검색이 끝난다.
- 퀵서치(⌥⌘F): 자체 파일명 색인으로 디스크 전체를 바로 찾는다. 색인은 실행하고 잠시 뒤 백그라운드에서 시작하고(지난 스냅샷이 있으면 읽고
  그 뒤 변경분만 재생), 종료할 때 저장한다. 색인 상태는 퀵서치 창의 상태 줄과 설정의 검색 탭에 보인다. 다른 앱에서도 부르려면
  설정 > 단축키에서 "퀵서치" 전역 단축키를 정한다.
- 색인에서 뺄 폴더는 설정의 검색 탭에서 더하고 뺀다(바꾸면 색인을 다시 만든다). 4단계에 따로 저장하던 목록은 처음 실행할 때 옮겨 온다.
- 외장 볼륨(USB·외장 디스크·디스크 이미지 등 시동 디스크가 아닌 로컬 볼륨)은 연결하면 색인하고, 꺼내면 색인에서 뺀다.
  디스크 전체를 다시 색인하지 않고 그 볼륨만 훑는다. 훑는 동안 상태 줄에 "USB 색인 중 · 항목 n"이 보인다. Time Machine 백업 디스크는 하지 않는다.
  네트워크 볼륨은 설정의 검색 탭에서 켜야 한다(기본 꺼짐). 다른 컴퓨터에서 바꾼 내용은 다시 연결할 때 반영된다.

보기:

- 보기 방식은 칸(탭)마다다. 보기 메뉴, ⌘1–⌘4, 위쪽 줄의 단추로 바꾸며 바꿔도 선택이 그대로다(지금 폴더 안의 항목).
- 폴더별 보기 기억: 폴더에서 바꾼 보기 방식·정렬·그룹·아이콘 크기·목록 컬럼·미리보기는 그 폴더에 기억하고, 그 폴더로 다시 가면
  적용한다. 기억이 없는 폴더는 전역 기본값을 쓴다. 보기 옵션(⌘J)의 "기본값으로 사용"은 지금 설정을 기본값으로, "이 폴더 초기화"는
  그 폴더의 기억을 지운다. 2단계의 목록 컬럼 구성은 처음 실행할 때 기본값으로 옮겨 온다.
  컬럼 보기에서 컬럼을 따라 들어가는 것은 "이동"이 아니라 보기 방식이 바뀌지 않는다(설정은 컬럼 보기로 들어온 폴더에 기억한다).
- 폴더 크기: 목록의 크기 칸에 폴더(패키지 포함)가 차지하는 디스크 크기가 나온다. 퀵서치 색인을 한 번 훑어 모든 폴더를 함께 세므로
  (수백만 항목에서 0.1초 안팎) 폴더마다 기다리지 않고, 크기순 정렬·크기로 묶기도 폴더에 된다. 크기는 할당 크기라 Docker 디스크 같은
  희소 파일은 실제로 쓰는 만큼만 센다. 색인에 없는 곳(제외 폴더, 권한이 없어 읽지 못한 폴더)은 빠지고, 하드 링크는 경로마다 세어
  `du`보다 조금 클 수 있다. 처음 색인이 끝나기 전에는 비어 있고(`--`), 바뀐 내용은 몇 초 안에 반영된다.
- 정렬과 그룹은 모든 보기 방식에 적용된다. 그룹은 목록(머리글 줄)과 아이콘(구간 머리글)에서 쓰고, 컬럼·갤러리는 묶지 않는다.
- 컬럼 보기: 홈 아래 폴더는 홈부터, 그 밖은 볼륨 맨 위부터 컬럼을 늘어놓는다. 숨김 폴더(예: ~/Library) 안을 보면 그 폴더도 앞 컬럼에 보인다.
  칸 안 검색(⌘F)의 결과는 여러 폴더의 항목이라 결과를 보는 동안만 목록으로 보여 주고, 검색을 닫으면 컬럼으로 돌아온다.
- 미리보기 패널(⇧⌘P)은 칸 오른쪽에 붙어 선택을 따라간다. 구분선을 끌어 너비를 바꾸고, 컬럼 보기에서는 같은 설정이 미리보기 컬럼이다.
- 썸네일: 아이콘·갤러리 보기, 미리보기 컬럼, 미리보기 패널이 같은 캐시를 쓴다. 목록은 아이콘만 쓴다.
- 실시간 갱신: 열린 폴더(컬럼 보기면 보이는 모든 컬럼)가 이 앱이나 다른 앱에서 바뀌면 바로 반영한다. 바뀐 항목만 고치므로
  선택·스크롤 위치·고치던 이름이 그대로다. FSEvents가 오지 않는 볼륨은 파일 작업 뒤 다시 읽기와 ⌘R로 갱신한다.
- 모든 보기 방식에서 열기·새 탭에서 열기·훑어보기·문맥 메뉴·이름 앞부분으로 고르기·파일 작업·그 자리 이름 변경·끌어 놓기·
  잘라내기 표시가 같다(아이콘은 이름 칸 위에, 갤러리는 큰 미리보기 아래 이름에서 고친다).

시스템 연동:

- 정보 가져오기(⌘I): 항목마다 창 하나(10개가 넘으면 요약 창 하나), 대상이 없으면 지금 폴더. 잠금·숨김·확장자·설명·권한·태그를 바꿀 수 있다.
- 태그: 문맥 메뉴와 파일 메뉴의 색 점(누르면 모든 대상에 붙이거나, 모두 가졌으면 뗀다)과 "태그…". 목록·컬럼은 이름 칸 끝에,
  아이콘은 이름 앞에, 갤러리는 정보 줄 끝에 최근 색 태그 3개를 점으로 보인다. 사이드바의 "태그" 묶음을 누르면 이 Mac에서
  그 태그가 붙은 항목을 칸 안 검색 결과로 보여 준다(Spotlight). 다른 앱이 태그를 바꿔도 바로 반영한다.
- iCloud Drive 항목은 상태 배지(자리 표시자·내려받는 중·올리는 중·오류)를 보이고, 문맥 메뉴에 "지금 다운로드"/"다운로드 항목 제거"가 해당될 때 나온다.
- 다음으로 열기·공유는 파일 메뉴와 문맥 메뉴의 하위 메뉴, 위쪽 줄의 공유 단추. 앱 메뉴의 "서비스"(빠른 동작 포함)는 모든 보기 방식의 선택을 받는다.
- 볼륨: 사이드바의 꺼낼 수 있는 볼륨 끝에 꺼내기 단추, 문맥 메뉴와 ⌘E. 꺼내면(다른 앱에서 꺼내도) 그 볼륨을 보던 탭은 홈으로 간다.
  사용 중이라 꺼내지 못하면 어느 앱이 쓰는지 한국어로 알린다.
- 서버에 연결(⌘K): smb·afp·nfs·ftp·webdav·vnc 주소, 최근 서버. 마운트되면 맨 앞 창의 활성 칸이 그 볼륨으로 간다.
- 터미널 앱은 설정 > 일반에서 고른다.

## 목표

**Dachsniff** = Finder가 하는 것은 전부 된다 + Finder의 불편함을 없앤다 + 추가 기능.

- **동등**: Finder에 있는 기능. 빠지면 Finder로 돌아가게 되므로 선택이 아니라 필수다.
- **플러스**: 불편 해소와 추가 기능. 매 단계에 섞어 넣어 초기부터 쓸 이유를 만든다.

## 로드맵

| 단계 | 동등 (Finder에 있는 것) | 플러스 (불편 해소·추가) |
|---|---|---|
| 1. 뼈대 (완료) | 목록 보기, 탐색, 아이콘, Quick Look | 편집 가능한 경로 바, 터미널 열기, 폴더 우선 정렬, Return으로 열기 |
| 2. 창 구조 (완료) | 사이드바(즐겨찾기·볼륨), 탭, 목록 컬럼 설정 | 자유 리사이징 N분할, 레이아웃 복원 |
| 3. 파일 작업 (완료) | 복사·이동·이름 변경·새 폴더·복제·별칭·압축·휴지통, 드래그앤드롭, 실행 취소 | 잘라내기/붙여넣기(⌘X/⌘V), 작업 큐·진행률·충돌 처리 |
| 4. 검색 (완료) | Spotlight 검색(내용 포함) | 퀵서치: 자체 파일명 인덱스 |
| 5. 보기 (완료) | 아이콘·컬럼·갤러리 보기, 썸네일, 보기 옵션(정렬·그룹·크기), 미리보기 패널, 실시간 갱신 | 폴더별 보기 기억, 경로 자동완성 |
| 6. 시스템 연동 (완료) | 정보 가져오기, 태그, 공유 메뉴, 다음으로 열기, 빠른 동작·서비스, iCloud 상태, 볼륨 꺼내기, 서버 연결 | 사이드바 태그로 이 Mac 전체 찾기, 모든 보기 방식의 태그 점 |
| 7. 대체 (완료) | | 기본 파일 뷰어 등록, 전역 단축키, 로그인 시 실행, 마지막 창을 닫아도 떠 있기·다시 열기 |

### 동등이 불가능한 것 (macOS 제약)

- 데스크탑 아이콘 표시: Finder 프로세스가 담당한다.
- Dropbox·OneDrive 등의 동기화 배지와 전용 메뉴: Finder 전용 확장이다.
- 일부 앱의 "Finder에서 보기"는 대체 앱으로 넘어오지 않는다.

## Finder 대신 쓰기

Dachsniff는 Finder를 끄지 않고 옆에서 대신 쓰는 앱이다(Finder는 항상 실행 중이고 끌 수 없다).

1. 앱을 서명해 응용 프로그램 폴더에 둔다: `SIGN_IDENTITY="Developer ID Application: …" bash Scripts/build-app.sh`,
   `ditto build/Dachsniff.app /Applications/Dachsniff.app`. 임시 서명(기본)으로도 대부분 되지만, 로그인 항목 등록(`SMAppService`)과
   폴더 기본 앱 지정은 서명이 바뀔 때마다(다시 빌드할 때마다) 끊기거나 다시 확인을 물을 수 있다. 빌드 폴더나 다운로드 폴더에서 실행하면
   로그인 시 실행을 켤 수 없다(설정 창이 이유를 보인다).
2. 설정(⌘,) > 일반 > "Dachsniff를 기본 파일 뷰어로 등록": 다른 앱의 "Finder에서 보기"(`NSFileViewer`)와 폴더 열기(폴더의 기본 앱)가
   Dachsniff로 온다. "Finder로 되돌리기"는 등록 전 값으로 돌린다. 시스템이 확인을 물을 수 있다.
3. 설정 > 일반 > 로그인 시 실행. 시스템 설정 > 일반 > 로그인 항목에서 허용해야 할 수 있다(설정 창에 바로가기가 보인다).
4. 설정 > 단축키: "Dachsniff 불러오기"(앞으로 가져오고 창이 없으면 연다)와 "퀵서치"(어디서든 퀵서치 창)를 정한다. 기본값은 없다.
5. 전체 디스크 접근 권한(시스템 설정 > 개인정보 보호 및 보안): 퀵서치 색인이 보호된 폴더까지 읽으려면 필요하다.

동작:

- 마지막 창을 닫아도 앱은 떠 있다. Dock 아이콘을 누르거나, 창 없이 앱으로 돌아오거나, "Dachsniff 불러오기"를 누르면 마지막으로 닫은 창을
  그대로(탭·분할·위치) 다시 연다. 종료(⌘Q)할 때도 창 배치를 저장하고, 창 없이 종료했으면 다음 실행 때 마지막으로 닫은 창을 연다.
- 폴더를 Dock 아이콘에 놓거나 `open -a Dachsniff 폴더`로 열면, 그리고 기본 앱으로 지정한 뒤 다른 앱이 폴더를 열면, 맨 앞 창의 활성 칸에
  새 탭으로 연다(창이 없으면 새 창). "Finder에서 보기"는 그 항목의 폴더를 새 탭으로 열고 항목을 선택한다.

Finder에 남는 것("동등이 불가능한 것"과 같다): 데스크탑 아이콘, Dock의 Finder 아이콘과 Finder 창(Finder를 이름으로 여는 앱, Finder에 직접
Apple 이벤트를 보내는 앱), "Finder에서 보기"를 자체 구현한 앱, Dropbox·OneDrive 같은 Finder 확장의 배지와 메뉴, 휴지통 비우기 등 Finder 메뉴의 일부.

## 계획된 모듈

7단계까지의 모듈은 모두 들어갔다.

## 설계 메모

### 퀵서치 (4단계)

Everything처럼 파일명을 즉시 검색한다. APFS에는 NTFS의 MFT·USN 저널에 해당하는 공개 API가 없어 자체 인덱스를 만든다.

- 최초 색인: `getattrlistbulk`로 볼륨을 병렬 순회한다 (이름, 부모, 크기, 수정일).
- 실시간 반영: FSEvents로 변경분만 갱신한다.
- 재실행: 인덱스 스냅샷과 마지막 FSEvents 이벤트 ID를 저장하고, 그 이후 변경분만 재생한다.
- 검색: 이름을 연속 버퍼에 모아 멀티스레드로 부분 문자열을 찾는다.
- Spotlight(`NSMetadataQuery`)는 숨김·시스템 경로가 빠지므로 내용 검색과 칸 안 검색(⌘F)에만 쓴다. 칸 안 이름 검색은 색인 결과도 합친다.
- 전체 디스크 접근 권한이 필요하다(없으면 보호된 폴더를 건너뛰고 퀵서치 창이 안내한다).
- 외장·네트워크 볼륨: 엔진은 볼륨을 건너가지 않으므로, 연결된 볼륨을 "볼륨 루트"로 실행 중에 더하고 뺀다
  (`QuickSearchEngine.setVolumeRoots`, 고르는 규칙은 `VolumeIndexPolicy`). 같은 인덱스에 넣으므로 결과·정렬은 하나로 나오고,
  `/`를 다시 색인하지 않는다. 볼륨 루트는 스냅샷 지문에 들지 않고 스냅샷을 읽은 직후 버린다(저장 때 떼어 내려면 수백 MB를 복사해야 한다).
  그래서 실행할 때마다, 연결할 때마다 그 볼륨을 다시 훑는다.
- 꺼내기: 앱에서 꺼내면 먼저 색인에서 놓고(`releaseVolumeRoot`, 작업자 스레드가 볼륨을 놓을 때까지 기다림) 꺼낸다. 다른 곳(Finder,
  `diskutil`)에서 꺼내면 DiskArbitration 해제 승인 콜백(`VolumeUnmountWatcher`)에서 같은 일을 하고 항상 승인한다. 응답 없는
  네트워크 볼륨이나 동의를 기다리는 시스템 호출에 멈춘 스레드는 끊을 수 없어 꺼내기가 "사용 중"으로 실패할 수 있다.

### 배포

샌드박스 없이 Developer ID 공증으로 배포한다. Mac App Store 샌드박스에서는 전체 디스크 접근이 사실상 불가능하다.

기본 빌드는 임시(ad-hoc) 서명이라 직접 빌드한 Mac에서만 그냥 열린다. 다른 Mac에서 내려받으면 Gatekeeper가 막는다.
배포용은 Developer ID로 서명하고 Apple 공증을 받는다(App Store Connect에 앱을 등록할 필요는 없다).

1. 처음 한 번: Apple 계정에서 앱 암호를 만들고(account.apple.com > 로그인 및 보안 > 앱 암호) 키체인에 공증 프로필로 저장한다.
   `xcrun notarytool store-credentials dachsniff --apple-id <Apple ID> --team-id <팀 ID> --password <앱 암호>`.
   팀 ID는 Developer ID 인증서 이름 끝의 괄호 안 값이다(`security find-identity -v -p codesigning`).
2. `bash Scripts/build-app.sh release --notarize`: 키체인의 Developer ID Application 인증서로 서명(hardened runtime)하고,
   공증을 받아 번들에 붙이고(staple), Gatekeeper 검사(`spctl`)를 한 뒤 `build/Dachsniff-<버전>.zip`을 만든다.
   인증서가 여러 개면 `SIGN_IDENTITY`, 프로필 이름이 다르면 `NOTARY_PROFILE`로 지정한다.
3. 배포 전에 `Resources/Info.plist`의 `CFBundleShortVersionString`·`CFBundleVersion`을 올린다.

hardened runtime에서 따로 필요한 권한(entitlement)은 없다. Apple 이벤트는 받기만 하고(폴더 열기 요청), 다른 앱에 보내지 않는다.
번들 ID `local.dachsniff.Dachsniff`는 공증에 문제가 없지만, 바꾸면 설정(UserDefaults)과 개인정보 보호 권한이 새 앱으로 취급된다.

### 보기 방식을 5단계에 둔 이유

아이콘·갤러리 보기는 썸네일 캐시가 있어야 쓸 만하고, 컬럼 보기는 선택·키보드·드래그 동작을 목록과 별도로 맞춰야 한다.

통합할 때의 결정:

- 탐색 화면은 보기 방식과 무관하게 `PaneContentView` 계약으로만 화면을 다룬다. 끌기·놓기·이름 변경·잘라내기 표시는 칸마다 하나인
  `FileItemInteractions`에 모아 네 화면이 같이 쓴다(놓기 규칙은 모두 `FileDropPlanner`).
- 보기 방식을 바꾸면 새 화면을 만들고 옛 화면은 버린다(한 칸에 화면 하나). 같은 폴더의 항목은 옮겨 담고, 컬럼 보기에서 나올 때는 다시 읽는다.
- 실시간 갱신의 판단(무엇이 바뀌었나, 행 단위로 맞출 수 있나)은 Core에 있고 화면은 그 결과대로 바뀐 곳만 그린다.

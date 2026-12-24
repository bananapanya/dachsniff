# 구조

코드가 어디에 있고 무엇을 맡는지. 작업 규칙은 [CONVENTIONS.md](CONVENTIONS.md).

| 위치 | 책임 |
|---|---|
| `Sources/DachsniffCore` | UI와 무관한 모델·로직 (테스트 대상) |
| `FileItem` | 항목 스냅샷 |
| `DirectoryLoader`, `LinkTargetReader` | 디렉터리 한 단계 읽기, 링크가 폴더를 가리키는지(끊긴 네트워크 볼륨이면 잠깐만 기다림) |
| `FileItemSorter` | 정렬 (폴더 우선) |
| `NavigationHistory` | 뒤로/앞으로 이력 |
| `PathResolver` | 입력한 경로(따옴표, `\ `, `file://` 포함)를 열 폴더와 고를 파일로 |
| `PaneLayout` (`Pane`, `PaneSplit`, `PaneNode`, `PaneTab`) | 창 하나의 N분할 트리, 칸마다의 탭, 활성 칸, 분할 비율. 탭을 칸 내용 영역에 놓기(`+TabDrop`), 창 사이 탭 주고받기(`+Transfer`: 같은 id로 떼기·넣기) |
| `WorkspaceState`, `WindowState`, `PaneLayoutStore` | 모든 창의 배치·사이드바·창 위치 저장/복원, 사라진 폴더는 홈으로 |
| `PaneGeometry` | 분할 비율 ↔ 포인트, 탭을 놓을 위치 계산 |
| `PaneDropZone` | 탭을 칸 내용 영역에 끌어 놓을 자리(가장 가까운 변의 바깥 28% 띠면 그쪽, 아니면 가운데)와 표시할 사각형 |
| `TearOffPlacement` | 창 밖으로 떼어 낸 창의 위치(잡은 탭이 커서 아래, 화면의 보이는 영역 안으로) |
| `FavoritesStore` | 즐겨찾기 저장/복원 |
| `StateFile` | 상태 JSON 읽기. 해석할 수 없는 파일은 덮어쓰기 전에 `.bak`으로 남긴다 |
| `VolumeLister`, `VolumeInfo`, `MountTable` | 마운트된 볼륨 목록, 응답 없는 네트워크 볼륨에서 멈추지 않고 확인해도 되는 경로인지 |
| `ColumnLayout` | 목록 컬럼 표시·순서·너비·정렬(보기 설정의 `listColumns`). `fittedWidths(viewport:inset:spacing:)`는 저장한 컬럼 구성을 바꾸지 않고 현재 표시할 너비를 계산한다 |
| `ColumnLayoutStore` | 2단계의 전역 목록 컬럼 저장. 이제는 첫 실행 때 보기 기본값으로 한 번 옮겨 오는 데만 쓴다 |
| `ViewSettings` (`ViewMode`, `Grouping`) | 폴더 하나의 보기 설정: 보기 방식, 정렬, 그룹, 아이콘·글자 크기, 미리보기, 목록 컬럼 |
| `ViewModeStore` | 폴더별 보기 기억(`view-settings.json`): 폴더마다의 설정과 전역 기본값, 오래 쓰지 않은 기억부터 버림 |
| `ViewModeSwitch` | 보기 방식 전환의 결정: 실제로 띄울 화면(컬럼의 검색 결과는 목록), 옮길 선택, 컬럼 줄의 시작, 아이콘 크기 단계 |
| `ItemGrouper`, `SectionedRows` | 종류·날짜·크기로 묶기(구간과 순서), 목록의 머리글 줄 |
| `ItemListDiff`, `ItemListPatch`, `RowChanges`, `ListAlignment`, `ItemKey` | 실시간 갱신: 다시 읽은 목록의 차이, 바뀐 이름만 고치기, 행 단위로 지우고 끼울 수 있는지. 큰 목록은 나란히 훑어 그대로인 항목을 건너뛰고, 앞 목록에서 만든 비교용 키를 다시 쓴다 |
| `DirectoryWatcher` (`DirectoryWatchCenter`) | FSEvents로 폴더 바로 아래의 변경 알림(몰린 변경은 모아서). 스트림 몇 개를 모든 탭이 나눠 쓰고, 폴더를 더할 때 돌던 스트림을 바꾸지 않아 그 사이의 변경을 놓치지 않는다 |
| `ColumnChain` | 컬럼 보기의 컬럼 줄 계산(첫 컬럼, 다시 쓸 컬럼) |
| `PathCompleter`, `PathCompletionState` | 경로 자동완성 후보와 키 입력 규칙(Tab, ↑↓, Return, Esc) |
| `FileOperations/` (`FileOperationQueue`, `FileOperation`, `FileUndoStack`, `FileConflict`) | 파일 작업 엔진: 복사·이동·이름 변경·새 폴더·복제·가상본·압축·휴지통, 볼륨별 큐, 진행률, 충돌, 실행 취소/복귀 |
| `RenameValidator`, `FinderNaming` | 이름 검사(쓸 수 없는 이름, 확장자 변경 확인), Finder식 이름("복사본", "무제 폴더", "가상본") |
| `TransferIntent`, `FileDropPlanner` | 끌어 놓기·붙여넣기가 복사인지 이동인지(같은 볼륨 이동, ⌥ 복사, ⌘ 이동), 놓을 수 없는 곳 |
| `CutMarker`, `PastePlanner` | 잘라내기 표시(클립보드 변경 번호에 묶임)와 붙여넣기 판정 |
| `FileOperationResult+Summary` | 작업이 바꾼 폴더(목록 다시 읽기), 실패 요약 문구 |
| `FileOperationRecord`, `FileOperationRetry` | 효과별 파일 식별자, 재시도할 원본과 병합 하위 항목 |
| `FilePreflight`, `FileOperationWarning` | 볼륨별 여유 공간 사전 검사, 공간 부족·영구 삭제(대치, 휴지통이 없는 위치) 확인 |
| `FileCopier`, `FileSystemPrimitives`, `TransferVersion` | copyfile(3) 복사(생성일 유지, 소켓 건너뛰기), 볼륨 형식의 차이를 흡수하는 이름 바꾸기, 복사하는 동안 원본이 바뀌었는지 |
| `AttributeFile` | ExFAT·FAT32에서 태그 같은 속성이 담기는 `._이름` 파일: 본 항목의 속성만 든 것은 따로 옮기지 않고, 그 볼륨이 담지 못하는 보통 파일은 빼고 복사한 뒤 원본을 남기고 알린다. macOS가 이름을 붙이거나 원본을 지우면서 사용자의 파일을 덮어쓰거나 지우게 되는 작업은 거절한다 |
| `FileOperationQuitGuard` | 완료 콜백이 끝난 뒤 종료, 오류 발생 시 종료 예약 취소 |
| `PlannedCopy`, `ItemSignature`, `FileOperationEngine+Planned` | 원본과 놓을 자리를 항목마다 정한 복사(`.copyEach`). 대치하기로 한 항목이 사용자가 본 상태 그대로일 때만 바꾼다. `ItemSignature`가 그 상태(안에 든 모든 파일의 크기와 수정일)다 |
| `FolderCompare/` (`FolderComparer`, `FolderCompareRun`, `FolderContentChecker`, `FolderComparison`, `SeenItem`, `FolderCompareOrder`, `FolderCompareNames`, `FolderCompareWatcher`, `FolderCompareText`) | 폴더 비교: 양쪽을 나란히 읽어 차이 찾기, 날짜만 다른 파일(고르면 모든 파일)의 내용 확인, 다른 앱이 바꾼 것 알아채기, 거르기·정렬, 한쪽으로 복사할 계획, 이름 짝짓기 규칙, 창의 문구 |
| `QuickSearchEngine` (`FileIndex`, `IndexBuilder`, `IndexUpdater`, `IndexSnapshot`, `IndexSearcher`, `FileEventStream`) | 빠른 검색 파일명 색인: 병렬 최초 색인, FSEvents 반영, 스냅샷 저장·재생, 멀티스레드 검색(`SearchQuery`) |
| `BrowserStatusText` | 상태 줄 문구: 항목 수·선택과 크기(폴더 전체 또는 고른 항목의 합), 볼륨 이름과 남은 공간 |
| `FolderSizeTable` | 색인으로 센 폴더 크기: 색인이 들고 있는 폴더별 디스크 사용량(할당 크기) 합(`IndexStore.subtreeAllocated`, 변경마다 상위 폴더에 차이만 더함)을 읽어 목록 항목에 채우기. 폴더를 열 때는 색인 잠금을 기다리지 않음 |
| `FolderSizeHistory/` (`FolderSizeSample`, `FolderSizeHistoryStore`, `FolderSizeChangeReport`, `FolderSizeChangeTree`, `FolderSizeTrend`, `FolderSizeTrendBuilder`, `FolderSizeTrendAxis`, `CalendarDay`, `FolderSizeHistoryText`) | 용량 변화: 색인에서 큰 폴더의 크기 모으기, 하루에 한 파일로 저장하고 오래된 것 솎아 내기, 두 기록의 차이를 겹치지 않는 줄로 나누기, 여러 폴더의 날짜별 크기(추이)를 기록을 한 번만 훑어 만들기, 추이 그래프의 눈금, 창의 문구 |
| `FreedMemory` | 색인을 새로 만들거나 저장하거나 내린 뒤 할당기가 붙들고 있는 메모리를 시스템에 돌려주기 |
| `SpotlightQueryString` | 검색어 → Spotlight 질의(이름, 내용 포함, 와일드카드, 따옴표) |
| `PaneSearchRequest`, `SearchResultSet`, `PaneSearchStatusText` | 칸 안 검색: 어디에 물을지(색인 병합 여부, 태그로 찾기), 결과 합치기(경로 중복 제거·상한), 상태 줄 문구와 결과 위치 |
| `FileInfo`, `FileInfoLoader`, `FileAttributeEditor`, `InfoText`, `PosixPermissions` | 정보 가져오기: 항목·여러 항목 요약 정보, 잠금·숨김·확장자·설명·권한 바꾸기, 표시 문구 |
| `FinderTag`, `TagService`, `FinderLabel`, `TagSelection`, `TagCatalog`, `CustomTagStore` | Finder 태그(xattr)와 옛 색 레이블 읽기·쓰기, 여러 항목의 태그 상태, 사용자 태그 목록, 태그 점 색 |
| `CloudSyncReader`, `CloudSyncStatus` | iCloud 상태(최신·내려받는 중·올리는 중·자리 표시자·오류)와 지금 다운로드·다운로드 항목 제거 |
| `ItemDecorationLoader`, `DecorationRequestQueue` | 행 장식(태그·iCloud)을 한 번에 읽기, 보이는 항목만 묶음으로 읽는 예약표 |
| `SystemIntegration/` (`OpenWithAppList`, `OpenWithRepresentatives`, `ServerAddress`, `RecentServersStore`, `ServerMountMatcher`, `VolumeEject`, `VolumeEjectTarget`, `DiskImageVolume`, `GoDestination`, `FileMenuPlan`) | 다음으로 열기 앱 목록, 서버 주소·최근 서버·마운트 대응, 꺼낼 수 있는 볼륨과 ⌘E 대상, 디스크 이미지 알아보기, 이동 메뉴 목적지, 문맥·파일 메뉴의 iCloud·꺼내기 줄 |
| `OpenRequest` (`OpenRequestParser`) | 다른 앱이 보낸 폴더 열기·"Finder에서 보기"를 요청으로 바꾸기 |
| `HotKeyAction`, `KeyCombination`, `HotKeySettingsStore` | 전역 단축키 동작·조합·저장(기본값 없음) |
| `DefaultFileViewerManager` | 기본 파일 뷰어(`NSFileViewer`, 폴더 기본 앱) 등록·복원과 이전 값 기억 |
| `SearchSettingsStore`, `IndexStatusText` | 빠른 검색 제외 폴더(설정 창과 색인이 같이 쓰는 저장소 하나, 4단계 키에서 옮김), 색인 상태 문구 |
| `WorkspaceState.lastClosedWindow` | 마지막으로 닫은 창(창이 없을 때 다시 열기, 다음 실행 때 복원) |
| `Theme/` (`ThemeID`, `AppearanceMode`, `ThemeMaterial`, `GlassAppearance`, `ThemePalette`, `ThemeRole`, `RGBAColor`, `ThemeSettingsStore`) | 여덟 가지 테마와 외관, 재질, 유리의 투명도와 색 농도, 역할별 라이트·다크 색, 대비 계산, 설정 저장(모르는 값은 기본) |
| `Sources/Dachsniff/App` | 앱 시작, 메인 메뉴 |
| `WorkspaceCoordinator` | 창 복원, 새 창, 상태 저장(변경 시 모아서, 종료 시), 마지막으로 닫은 창 다시 열기, 빠른 검색·열기 요청·서버 연결의 폴더를 맨 앞 창에 열기, 해제된 볼륨을 보던 탭을 홈으로(`+Requests`), 폴더 비교 창 열기와 비교한 항목을 탐색 창에서 보기(`+FolderCompare`), 창 사이 탭 옮기기·새 창으로 떼어 내기(`+TabTransfer`) |
| `AppCommandRouter` | 앱 전체 명령: 열기 요청(폴더 열기·Finder에서 보기, 준비 전 요청은 모아 둠), 다시 열기(Dock·활성화·전역 단축키), 전역 단축키, 설정 창, 서버에 연결 |
| `MainMenuBuilder` (`+FileGo`), `FileMenuController` | 메인 메뉴(끝은 도움말 메뉴, `NSApp.helpMenu`). 파일 메뉴의 다음으로 열기·공유·태그는 메뉴가 열릴 때 활성 칸의 선택으로 채운다 |
| `Sources/Dachsniff/Services` | 설정, 외부 앱 실행, Quick Look, 볼륨 감시(`VolumeMonitor`), 빠른 검색 색인, Spotlight |
| `FileOperationCoordinator` | 앱에 하나인 작업 큐·실행 취소 목록. 작업 뒤 열린 탭 다시 읽기, 실패 알림, 충돌 대화상자 연결 지점(`conflictPresenter`), 진행률 창이 관찰할 `queue` |
| `PasteboardService` | 파일 오려두기·복사하기·붙여넣기. Finder와 같은 클립보드 형식, 잘라낸 항목 표시 |
| `FolderViewSettings` | 앱에 하나인 폴더별 보기 기억(`ViewModeStore`). 바뀌면 같은 폴더를 보는 탭에 알림, 잇따르는 변경은 모아서 저장 |
| `FolderWatchController` | 탐색 화면 하나가 보는 폴더들(컬럼 보기면 모든 컬럼)의 `DirectoryWatcher` |
| `FolderCompareSession` | 폴더 비교 창 하나의 비교: 백그라운드에서 비교하고 이어서 내용을 확인한다. 다시 시작하면 앞 비교의 늦은 결과는 버린다 |
| `WindowSizeMemory` | 폴더 비교 창과 용량 변화 창의 크기를 기억했다가 다음에 열 때 되돌린다 |
| `ThumbnailCache` | Quick Look 썸네일 생성과 메모리 캐시. 아이콘·갤러리·미리보기 컬럼·미리보기 패널이 같이 쓴다 |
| `SearchIndexService` (`+Volumes`, `+Exclusions`) | 빠른 검색을 처음 열거나 색인 다시 만들기를 선택할 때 색인을 시작한다. 종료 시 저장, 상태 관찰, 제외 폴더 관리도 담당한다. `beginTemporaryUse`는 돌려준 것을 들고 있는 동안만 색인을 켠다 |
| `FolderSizeHistoryService`, `FolderSizeReader` | 용량 변화: 사용자가 켰으면 하루에 한 번 색인을 잠깐 켜서 폴더 크기를 기록하고, 고른 날의 기록과 지금을 비교하고, 이어서 추이를 읽는다 |
| `FolderSizeService` | 앱에 하나인 폴더 크기 표(`SearchIndexService.folderSizes`): 색인이 바뀌면 몇 초 안에 탐색 화면에 알림(다시 세지 않음) |
| `SpotlightSearch` | `NSMetadataQuery`로 이름·내용·태그 검색(폴더 아래 또는 이 Mac), 찾는 대로 묶음 전달. 결과가 많아도 화면이 멈추지 않게 조금씩 나눠 읽는다 |
| `TagCenter`, `InfoWindowPresenter`, `PendingMetadataWrites` | 태그 읽기·쓰기 창구(바뀌면 알림), 정보 창·요약 창 띄우기(속성이 바뀌면 알림), 종료 전에 끝나기를 기다릴 속성 쓰기 |
| `BoundedLookup`, `FolderDisplayCache`, `FolderProbe` | 메인 스레드를 오래 막지 않는 디스크 읽기: 짧게만 기다리는 조회, 폴더 이름·아이콘, 폴더가 곧바로 답하는지 |
| `OpenWithMenu`, `ShareMenu`, `SystemServices`, `FileServicesProvider` | 다음으로 열기·공유 하위 메뉴와 공유 선택기, 앱 메뉴의 서비스 메뉴와 선택한 파일 내주기 |
| `VolumeEjector`, `VolumeEjectCommand`, `ServerConnector` | 볼륨 꺼내기(실패하면 한국어 설명), 서버 주소 열기와 마운트 기다리기 |
| `OpenRequestHandler`, `HotKeyController` (`GlobalHotKey`), `LaunchAtLoginService`, `DefaultFileViewerService`, `FullDiskAccessService` | 열기 요청 받기, 전역 단축키 등록, 로그인 시 실행, 기본 파일 뷰어, 전체 디스크 접근 권한 확인·설정 화면 열기 |
| `UpdateService` (`UpdateSchedule`, `UpdateClient`, `UpdateInstaller`, `UpdateSignature`, `UpdatePanel`) | 자동 업데이트와 직접 확인, 재시도 일정, 내려받기와 서명 검증, 진행 상황 표시, 종료 시 앱 번들 교체 |
| `Sources/Dachsniff/UI` | 창, 사이드바, 칸, 탭, 탐색 화면, 보기 방식 화면, 경로 바, 검색 막대, 빠른 검색 창 |
| `BrowserWindowController` | 창 하나의 `PaneLayout`을 갖고 바꾸는 곳. 탭·분할 메뉴 명령, 활성 칸 추적, 탐색 화면 만들기·연결(`+Browsers`), 탭 끌어 놓기와 창 사이 주고받기(`+TabTransfer`), 탭 문맥 메뉴(`+TabMenu`), 비교할 두 폴더 정하기(`+FolderCompare`) |
| `MenuCommandScope` | 시트나 패널 앞에서 누른 단축키를 뒤의 탐색 창이 받아도 되는지 |
| `WindowSplitViewController` | 사이드바(접기·너비 조절)와 칸 영역의 분할 |
| `SidebarViewController` | 사이드바(즐겨찾기·위치) 표시와 선택 |
| `PaneAreaViewController` | 분할 트리를 중첩 분할 뷰로 그림. 탭 id별 탐색 화면을 살려 둠 |
| `PaneSplitView` | 분할 노드 하나. 비율대로 배치, 구분선 끌기를 모델에 알림 |
| `PaneViewController` | 칸 하나: 탭 막대 + 선택된 탭의 탐색 화면 |
| `PaneContentDropView`, `PaneDropOverlayView` | 칸 내용 영역: 끌어 온 탭의 놓을 자리 표시(반투명 강조색, 흐려지며 나타나고 자리 사이를 미끄러짐)와 받기. 탭 형식만 받고 파일 끌기는 안쪽 화면이 받는다 |
| `TabBarView`, `TabItemView` (`+Drag`), `TabMenuButton`, `TabDropIndicatorView` | 탭 막대와 탭: 선택, 닫기, 문맥 메뉴, 끌어서 순서 바꾸기·다른 칸·다른 창으로 옮기기. 탭 막대에서 창 배치와 테마를 바꾸고, 칸이 여럿이면 활성 칸의 탭에 점을 표시한다. 탭 추가·닫기·순서 바꾸기와 놓을 자리 표시는 짧게 움직인다 |
| `TabDragSession` | 받는 곳 없이 끝난 탭 끌기: 탐색 창 밖이면 새 창으로 떼어 내기(Esc 취소는 무시) |
| `BrowserViewController` | 탐색 화면 하나(경로 바 + 보기 방식 화면 + 상태). 탭 하나가 이 컨트롤러 하나. 화면과는 `PaneContentView`로만 이야기한다 |
| `BrowserViewController+ViewMode`, `+ViewMenu`, `+Loading`, `+LiveRefresh`, `+FolderSizes` | 보기 방식 전환·폴더별 보기 기억 적용, 보기 메뉴 명령과 검사, 폴더 읽기, 실시간 갱신, 목록의 폴더 크기 |
| `BrowserStatusBar` | 맨 아래 줄: 왼쪽은 항목 수·선택·크기, 오른쪽은 볼륨과 남은 공간(백그라운드에서 읽음) |
| `BrowserToolbar` (`BrowserToolbarView`, `ViewModeSwitcher`, `ViewModeMenuButton`, `ToolbarButton`) | 위쪽 줄: 뒤로·앞으로·위로, 경로 바, 보기 방식 단추, 미리보기, 공유, 터미널, 검색(칸 안 검색 막대 열기·닫기). 좁은 칸에서는 터미널 → 공유를 숨기고 보기 방식을 메뉴 단추 하나로 접어 경로 바 자리를 지킨다. 검색 단추는 접지 않는다 |
| `BrowserContentController` | 내용 영역: 지금 보기 방식의 화면 하나(옛 화면은 버림)와 오른쪽 미리보기 패널(접기·너비 조절) |
| `FileBrowsingView`, `PaneContentView`, `ColumnNavigatingView` | 모든 보기 방식의 계약(열기·선택·Quick Look, 설정 적용, 상태를 지키는 갱신, 이름 변경), 컬럼 보기의 탐색 계약 |
| `FileItemInteractions` | 모든 보기 방식이 같이 쓰는 끌기·놓기 판정(`FileDropPlanner`), 그 자리 이름 변경, 잘라내기 표시 |
| `FileListViewController`, `FileListColumns`, `FileDateCellView` | 목록의 컬럼 구성과 가용 너비에 따른 날짜 표시, 그룹 머리글 줄, 행 단위 갱신, 끌어 놓기(`+DragDrop`) |
| `FileCollectionController` (`IconViewController`, `GalleryViewController`) | 아이콘·갤러리 보기: 격자·필름 띠, 썸네일, 키보드, 이름 칸 위 입력란으로 이름 변경, 끌어 놓기 |
| `ColumnViewController` (`BrowserColumn`) | 컬럼 보기: 컬럼 줄, 미리보기 컬럼, ←→, 컬럼마다 다시 읽기, 끌어 놓기·이름 변경 |
| `PreviewPaneViewController` | 미리보기 패널: Quick Look·큰 썸네일, 정보, 폴더 크기 계산 |
| `ViewOptionsPanelController`, `ViewOptionsCoordinator` | 보기 옵션 패널(⌘J)과, 그 패널을 활성 칸의 폴더 설정에 묶기 |
| `PathCompletionController` (`PathCompletionPopup`) | 경로 바 입력의 자동완성 목록 |
| `FileRenameController` | 그 자리 이름 변경(확장자 뺀 선택, 검사, 확인, Esc 취소). 모든 보기 방식이 같이 쓴다 |
| `BrowserViewController+FileCommands` | 파일·편집·문맥 메뉴의 파일 작업 명령과 메뉴 검사 |
| `FileDragSupport` | 목록·탭·사이드바가 같이 쓰는 파일 끌어 놓기 판정과 커서 표시 |
| `FileOperationErrorPresenter` | 오류별 경로·사유 전체 표시와 실패 항목 재시도 |
| `QuickSearchWindowController` (`QuickSearchViewController`, `QuickSearchResultsView`, `QuickSearchFilterBar`, `QuickSearchStatusBar`) | 빠른 검색 창: 입력할 때마다 색인 검색, 종류·정렬, 색인 상태와 권한 안내, 열기·탐색 창에서 보기 |
| `FolderCompare/` (`FolderCompareWindowController`, `FolderCompareViewController`, `FolderCompareResultsView`, `FolderCompareRootView`, `FolderCompareNameMatcher`) | 폴더 비교 창: 두 폴더 고르기, 차이 목록과 거르기, 한쪽으로 복사(대치하기 전에 묻기), 훑어보기·탐색 창에서 보기 |
| `FolderSizeChanges/` (`FolderSizeChangesPresenter`, `FolderSizeChangesModel`, `FolderSizeChangesViewController`, `FolderSizeChangesTable`, `FolderSizeTrendView`, `FolderSizeTrendPlot`, `FolderSizeChangesWindowController`) | 용량 변화 창: 기록 켜고 끄기, 비교할 날 고르기, 변한 폴더 목록, 고른 폴더(없으면 전체)의 추이 그래프, 탐색 창에서 열기. 창이 열려 있고 비교할 기록이 있는 동안만 색인을 켜 둔다 |
| `SearchBarView` (`LiveSearchField`), `PaneSearchController`, `BrowserViewController+Search` | 칸 안 검색(⌘F): 막대(조합 중인 한글까지 바로 찾는 입력란), Spotlight와 색인 결과 합치기, 결과 모드의 목록·상태 줄·명령, 사이드바 태그로 찾기 |
| `FileContextMenu` | 항목 문맥 메뉴(모든 보기 방식): 열릴 때마다 대상에 맞춰 다음으로 열기·공유·태그·iCloud·꺼내기를 채운다 |
| `BrowserViewController+SystemCommands` | 정보 가져오기, iCloud 내려받기·비우기, 꺼내기, 공유 단추, 이동 메뉴 목적지, 서비스 메뉴에 선택 내주기 |
| `ItemDecorationController`, `FileNameCellView`, `IconDecorationViews` | 칸 하나의 태그 점·iCloud 배지: 보이는 항목만 백그라운드에서 읽고 태그·속성 알림과 실시간 갱신에 다시 읽기, 목록·컬럼 이름 칸 끝과 아이콘 이름 첫 줄 앞뒤, 갤러리 정보 줄 |
| `SidebarViewController` (`+Menu`, `+Tags`) | 사이드바 문맥 메뉴와 꺼내기 단추, "태그" 묶음(색 태그 + 사용자 태그) |
| `InfoWindowController`, `InfoSummaryWindowController`, `TagEditorPresenter`, `TagMenuSection`, `TagDotsView`, `CloudStatusBadgeView` | 정보 창·요약 창, 태그 편집, 메뉴의 태그 점 줄, 태그 점·iCloud 배지 그리기 |
| `ConnectToServerPanelController` | 서버에 연결(⌘K) 대화상자, 최근 서버 |
| `Settings/` (`SettingsWindowController`, `SettingsBindings.swift`의 `SearchSettingsBinding` 등) | 설정 창(⌘,): 일반(터미널, 로그인 시 실행, 기본 파일 뷰어), 모양(외관, 재질, 테마 견본 `ThemeSwatchCard`), 단축키(전역), 검색(색인 상태, 제외 폴더, 다시 만들기). `SetupAssistantWindowController`: 처음 실행할 때 표시하는 초기 설정 창 |
| `Theme/` (`ThemeManager`, `Theme`, `ThemeMenu`, `ChromeSurface`, `GlassTintView`, `ThemedTableRowView`, `SidebarBackgroundView`) | 테마 변경은 열린 창의 역할별 동적 색과 재질을 모두 갱신한다. `GlassSettingsControls`에서 바꾼 투명도와 색 농도는 `glassDidChangeNotification`으로 유리 바탕에만 반영한다 |
| `ChromeMotion`, `ChromeHoverView` | 탭과 보기 방식의 선택 표시 이동, 단추와 탭의 호버 효과. 클릭 영역은 최종 위치를 따르며 동작 줄이기를 존중한다 |
| `PanelBackground`, `PanelSection` | 설정, 정보, 보기 옵션, 파일 충돌 비교에서 공유하는 테마 바탕과 둥근 섹션 |

모델이 유일한 원본이다. 사용자 동작은 `BrowserWindowController.update`로 `PaneLayout`을 바꾸고, 칸 영역은 바뀐 레이아웃과 지금 뷰를 id로 맞춰 바뀐 곳만 다시 그린다.

## 설계 메모

### 빠른 검색 (4단계)

Everything처럼 파일명을 즉시 검색한다. APFS에는 NTFS의 MFT·USN 저널에 해당하는 공개 API가 없어 자체 인덱스를 만든다.

- 최초 색인: `getattrlistbulk`로 볼륨을 병렬 순회한다 (이름, 부모, 크기, 수정일).
- 실시간 반영: FSEvents로 변경분만 갱신한다. 이벤트는 힌트로만 쓰고 디스크를 읽어 맞춘다. 옮기거나 복제한 폴더는 안쪽 항목의
  이벤트가 오지 않으므로 그 아래를 모두 다시 읽는다. 한 폴더에 변경이 몰리면 항목별로 맞추는 대신 폴더를 한 번 다시 읽는데,
  큰 폴더일수록 더 많이 몰려야 그렇게 한다(32건에서 500건).
- 버려진 변경: 콜백이 30초쯤 막히거나 디스크가 몹시 바쁘면 FSEvents가 변경을 버리고 전체를 다시 훑으라고 알린다. 콜백에서는 받아 두기만
  하고(`EventSink`), 스트림은 색인을 시작하기 전에 켠다. 그래도 그런 알림이 오면 앞선 전체 색인에서 10분이 지난 뒤에 한 번 다시 색인한다.
- 재실행: 인덱스 스냅샷과 마지막 FSEvents 이벤트 ID를 저장하고, 그 이후 변경분만 재생한다. 스냅샷이 수백 MB라 켜 둔 동안에는
  여섯 시간에 한 번까지만 저장하고, 끌 때 저장한다.
- 전체를 훑은 지 2주가 지나면 백그라운드에서 다시 색인한다(실시간 반영에서 어긋난 것이 쌓이지 않게). 그동안에는 옛 인덱스로 검색한다.
- 검색: 이름을 연속 버퍼에 모아 멀티스레드로 부분 문자열을 찾는다.
- Spotlight(`NSMetadataQuery`)는 숨김·시스템 경로가 빠지므로 내용 검색과 칸 안 검색(⌘F)에만 쓴다. 칸 안 이름 검색은 색인 결과도 합친다.
- 전체 디스크 접근 권한이 없으면 보호된 폴더와 열 때마다 권한을 묻는 폴더를 건너뛴다. 빠른 검색 창에서 권한 설정을 안내한다.
- 외장·네트워크 볼륨: 엔진은 볼륨을 건너가지 않으므로, 연결된 볼륨을 "볼륨 루트"로 실행 중에 더하고 뺀다
  (`QuickSearchEngine.setVolumeRoots`, 고르는 규칙은 `VolumeIndexPolicy`). 같은 인덱스에 넣으므로 결과·정렬은 하나로 나오고,
  `/`를 다시 색인하지 않는다. 볼륨 루트는 스냅샷 지문에 들지 않고 스냅샷을 읽은 직후 버린다(저장 때 떼어 내려면 수백 MB를 복사해야 한다).
  그래서 실행할 때마다, 연결할 때마다 그 볼륨을 다시 훑는다.
- 꺼내기: 앱에서 꺼내면 먼저 색인에서 놓고(`releaseVolumeRoot`, 작업자 스레드가 볼륨을 놓을 때까지 기다림) 꺼낸다. 다른 곳(Finder,
  `diskutil`)에서 꺼내면 DiskArbitration 해제 승인 콜백(`VolumeUnmountWatcher`)에서 같은 일을 하고 항상 승인한다. 응답 없는
  네트워크 볼륨이나 동의를 기다리는 시스템 호출에 멈춘 스레드는 끊을 수 없어 꺼내기가 "사용 중"으로 실패할 수 있다.

### 보기 방식을 5단계에 둔 이유

아이콘·갤러리 보기는 썸네일 캐시가 있어야 쓸 만하고, 컬럼 보기는 선택·키보드·드래그 동작을 목록과 별도로 맞춰야 한다.

통합할 때의 결정:

- 탐색 화면은 보기 방식과 무관하게 `PaneContentView` 계약으로만 화면을 다룬다. 끌기·놓기·이름 변경·잘라내기 표시는 칸마다 하나인
  `FileItemInteractions`에 모아 네 화면이 같이 쓴다(놓기 규칙은 모두 `FileDropPlanner`).
- 보기 방식을 바꾸면 새 화면을 만들고 옛 화면은 버린다(한 칸에 화면 하나). 같은 폴더의 항목은 옮겨 담고, 컬럼 보기에서 나올 때는 다시 읽는다.
- 실시간 갱신의 판단(무엇이 바뀌었나, 행 단위로 맞출 수 있나)은 Core에 있고 화면은 그 결과대로 바뀐 곳만 그린다.

### 폴더 비교

백업 디스크나 NAS에 빠진 파일을 찾아 보내는 기능이다. 동기화가 아니다. 틀렸을 때 잃는 것이 없는 쪽으로 정했다.

- 어느 쪽에서도 지우지 않는다. 한쪽에만 있는 항목은 "없는 쪽으로 복사"만 할 수 있다.
- 크기와 수정일이 같으면 같은 파일로 본다. 내용을 모두 읽으면 외장 디스크에서 몇 시간이 걸린다. 크기가 같고 수정일만 다른 파일은
  NAS로 복사하면서 날짜가 바뀐 경우가 많아, 비교가 끝난 뒤 내용을 읽어 같으면 목록에서 뺀다.
- 사용자가 "내용까지 비교"를 켜면 크기와 수정일이 같은 파일도 읽는다(백업 손상 확인). 그런 파일은 백만 개를 넘을 수 있어 줄로 만들지
  않고 `UncheckedItems`에 작게 담았다가, 다르다고 밝혀진 것만 줄로 넣는다. 읽지 못했거나 읽는 사이 바뀐 파일은 같다고
  하지 않고 개수를 알린다. 그런 파일이 든 패키지는 날짜와 상관없이 어느 쪽이 최신인지 모르는 것으로 본다(`mayBeDamaged`). 직접 골라야만
  복사하므로, 손상된 쪽이 온전한 쪽을 저절로 대치하지 않는다. 읽는 동안에는 Mac이 잠들지 않게 한다.
- 읽지 못한 폴더는 "없음"으로 보지 않는다. 비교하는 동안 디스크가 빠지면 결과를 버리고 실패로 알린다.
- 아무것도 고르지 않고 복사하면 받는 쪽에 없거나 분명히 더 오래된 항목만 보낸다. 받는 쪽이 최신이거나 어느 쪽이 최신인지 모르면 직접
  골라야 한다. 한쪽은 파일이고 한쪽은 폴더인 항목은 복사하지 않는다. `.DS_Store`처럼 비교하지 않는 파일은 어느 쪽이 최신인지
  정할 때도 세지 않는다.
- 대치는 `PlannedCopy.replacing`에 적은 상태가 지금도 같을 때만 한다. 패키지는 안에 든 모든 파일을 보고, 비교하지 않는 파일도
  넣는다. 치우기 직전에 한 번 더 확인하고, 영구 삭제할지 묻는 동안 바뀌었으면 지우지 않는다. 비교한 뒤에 고친 내용을 잃지 않기 위해서다.
- 복사를 마치면 통째로 새로 만든 줄만 목록에서 뺀다. 그사이 생긴 폴더와 합쳤거나 이름을 바꿔 둘 다 남긴 줄은 그대로 두고 다시
  비교하라고 알린다. 비교를 시작한 뒤 앱의 다른 작업이나 다른 앱이 두 폴더 안을 바꿨을 때도 같다. 다른 앱의 변경은 FSEvents로
  안다(`FolderCompareWatcher`). 이 창에서 복사한 자리는 다른 앱(동기화, 색인)이 손대도 알리지 않는다.
- 고른 줄이 저절로 모두 사라지면 복사 단추의 뜻이 "고른 것"에서 "빠진 것 전부"로 바뀐다. 두 번 클릭의 두 번째가 그것을 누르지
  않게 두 번 클릭 간격만큼 단추를 무시한다.
- 볼륨마다 다른 것은 비교에서 흡수한다: 한글 이름의 NFC·NFD, 대소문자, FAT32의 2초 단위 날짜, 확장 속성을 두는 `._이름` 파일.
  ExFAT·HFS+·APFS는 날짜를 초까지 지키는 것을 실제 볼륨에서 확인했다. 그래서 FAT가 아니면 1초만 달라도 내용을 읽는다.
- iCloud에서 내려받지 않은 파일은 읽지 않고 "날짜만 다름"으로 둔다. macOS 13의 자리 표시 파일(`.이름.icloud`)은 따로 알아보지
  않는다(일반 복사도 같다).

### 용량 변화

"지난주보다 어디가 커졌나"에 답하는 기능이다. 폴더 크기는 색인이 이미 알고 있으므로 하루에 한 번 적어 두기만 하면 된다.

- 처음에는 꺼져 있다. 폴더 이름과 크기를 날마다 남기는 일이라 사용자가 정한다.
- 색인은 메모리를 700MB쯤 쓴다. 기록과 창은 색인을 잠깐 빌리고(`SearchIndexService.beginTemporaryUse`), 마지막으로 놓으면 스냅샷을
  저장하고 내린다. 그사이 빠른 검색을 열면 내리지 않고 이어 쓴다.
- 색인을 내려도 macOS의 할당기가 큰 블록을 붙들고 있어 메모리 사용량이 줄지 않는다. `FreedMemory`가 그 블록을 밀어낸다.
- 1MB보다 작거나 8단계보다 깊은 폴더는 적지 않는다. 그 몫은 상위 폴더의 크기에 들어 있다. 770만 항목이 있는 디스크에서 하루 기록이 270KB다.
- 폴더 하나가 커지면 상위 폴더도 모두 커진다. 한 변화가 여러 번 보이지 않게 겹치지 않는 줄로 나눈다. 모든 줄과 "목록에 없는 작은 변화"를
  더하면 전체 변화와 같다.
- 읽지 못한 폴더의 변화는 모르는 것으로 보고 상위 폴더에서도 뺀다. 권한이 생긴 날 갑자기 커진 것처럼 보이지 않게 하기 위해서다.
- 센 범위(색인 루트와 제외 규칙)가 다른 기록끼리는 비교하지 않는다. 외장 볼륨은 연결한 날에만 보이므로 적지 않는다.
- 추이는 표를 보인 뒤에 읽는다. 기록 하나를 푸는 일(압축 풀기와 JSON 읽기)이 시간의 대부분이라, 표의 모든 줄과 전체의 점을 기록마다
  한 번만 풀어 함께 만들고 푼 기록은 바로 버린다. 폴더 3만 개짜리 기록 79개(1년치)에 2초 안팎이다. 새로 비교하거나 창을 닫으면 기록 하나를
  읽는 사이에 멈춘다. 줄을 고르는 것만으로는 다시 읽지 않는다.
- 추이의 값은 표와 뜻이 같다. 어느 날의 점에서 지금까지의 차이는 그날과 비교한 표의 변화와 같고, "(나머지)" 줄은 따로 표시한 폴더를 뺀 크기다.
- 추이에서 읽지 못한 폴더는 이렇게 다룬다(`FolderSizeTrend`).
  - 그날 읽지 못한 폴더와 그 안의 폴더는 그날의 점이 없다.
  - 그 상위 폴더는 표처럼 "그사이 변하지 않았다"고 보고 지금 크기로 채운다. 시동 디스크에는 늘 읽지 못하는 폴더가 있어서, 하나라도 있는
    날을 모두 빼면 전체의 점이 남지 않는다.
  - 다만 그 뒤 처음 읽힌 크기가 지금과 20MB 넘게 다르면 채운 값이 없던 오르내림을 만들므로 그날의 점을 뺀다.
- 추이의 세로축은 큰 폴더의 1% 변화도 보이게 0에서 시작하지 않을 수 있다. 대신 눈금마다 값을 적고, 축의 폭을 크기의 2% 아래로 줄이지 않아
  거의 그대로인 폴더는 평평하게 보인다. 가로 자리는 날짜에 비례한다(한 달은 날마다, 그 앞은 한 주에 하나).

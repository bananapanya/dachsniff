# FinderPlus

Finder 대체를 목표로 하는 macOS 파일 매니저. Swift + AppKit, macOS 13 이상.

## 빌드와 실행

```bash
bash Scripts/build-app.sh        # build/FinderPlus.app 생성 (release)
open build/FinderPlus.app
```

- Xcode에서 열려면 `open Package.swift`
- 단위 테스트: `swift test` (Swift Testing을 쓰므로 Xcode 없이도 실행된다)
- 임시(ad-hoc) 서명이라 다시 빌드하면 문서/데스크탑/다운로드 폴더 접근 권한을 다시 물을 수 있다.
- 퀵서치 색인은 디스크 전체를 읽으므로 **전체 디스크 접근 권한**이 있어야 빠짐없이 찾는다
  (시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한에 FinderPlus 추가). 없으면 보호된 폴더(메일, 사파리 등)를
  건너뛰고, 퀵서치 창 상태 줄에 "읽지 못한 폴더 n개"와 설정 바로가기가 보인다. 다시 빌드하면 권한을 다시 줘야 할 수 있다.

## 구조

| 위치 | 책임 |
|---|---|
| `Sources/FinderPlusCore` | UI와 무관한 모델·로직 (테스트 대상) |
| `FileItem` | 항목 스냅샷 |
| `DirectoryLoader` | 디렉터리 한 단계 읽기 |
| `FileItemSorter` | 정렬 (폴더 우선) |
| `NavigationHistory` | 뒤로/앞으로 이력 |
| `PathResolver` | 입력 경로 검증·변환 |
| `PaneLayout` (`Pane`, `PaneSplit`, `PaneNode`, `PaneTab`) | 창 하나의 N분할 트리, 칸마다의 탭, 활성 칸, 분할 비율 |
| `WorkspaceState`, `WindowState`, `PaneLayoutStore` | 모든 창의 배치·사이드바·창 위치 저장/복원, 사라진 폴더는 홈으로 |
| `PaneGeometry` | 분할 비율 ↔ 포인트, 탭을 놓을 위치 계산 |
| `FavoritesStore` | 즐겨찾기 저장/복원 |
| `VolumeLister`, `VolumeInfo` | 마운트된 볼륨 목록 |
| `ColumnLayout`, `ColumnLayoutStore` | 목록 컬럼 표시·순서·너비·정렬 저장 |
| `FileOperations/` (`FileOperationQueue`, `FileOperation`, `FileUndoStack`, `FileConflict`) | 파일 작업 엔진: 복사·이동·이름 변경·새 폴더·복제·가상본·압축·휴지통, 볼륨별 큐, 진행률, 충돌, 실행 취소/복귀 |
| `RenameValidator`, `FinderNaming` | 이름 검사(쓸 수 없는 이름, 확장자 변경 확인), Finder식 이름("복사본", "무제 폴더", "가상본") |
| `TransferIntent`, `FileDropPlanner` | 끌어 놓기·붙여넣기가 복사인지 이동인지(같은 볼륨 이동, ⌥ 복사, ⌘ 이동), 놓을 수 없는 곳 |
| `CutMarker`, `PastePlanner` | 잘라내기 표시(클립보드 변경 번호에 묶임)와 붙여넣기 판정 |
| `FileOperationResult+Summary` | 작업이 바꾼 폴더(목록 다시 읽기), 실패 요약 문구 |
| `QuickSearchEngine` (`FileIndex`, `IndexBuilder`, `IndexUpdater`, `IndexSnapshot`, `IndexSearcher`, `FileEventStream`) | 퀵서치 파일명 색인: 병렬 최초 색인, FSEvents 반영, 스냅샷 저장·재생, 멀티스레드 검색(`SearchQuery`) |
| `SpotlightQueryString` | 검색어 → Spotlight 질의(이름, 내용 포함, 와일드카드, 따옴표) |
| `PaneSearchRequest`, `SearchResultSet`, `PaneSearchStatusText` | 칸 안 검색: 어디에 물을지(색인 병합 여부), 결과 합치기(경로 중복 제거·상한), 상태 줄 문구와 결과 위치 |
| `Sources/FinderPlus/App` | 앱 시작, 메인 메뉴 |
| `WorkspaceCoordinator` | 창 복원, 새 창, 상태 저장(변경 시 모아서, 종료 시), 퀵서치에서 고른 항목을 맨 앞 창의 활성 칸에 열기 |
| `Sources/FinderPlus/Services` | 설정, 외부 앱 실행, Quick Look, 볼륨 감시(`VolumeMonitor`), 퀵서치 색인, Spotlight |
| `FileOperationCoordinator` | 앱에 하나인 작업 큐·실행 취소 목록. 작업 뒤 열린 탭 다시 읽기, 실패 알림, 충돌 대화상자 연결 지점(`conflictPresenter`), 진행률 창이 관찰할 `queue` |
| `PasteboardService` | 파일 오려두기·복사하기·붙여넣기. Finder와 같은 클립보드 형식, 잘라낸 항목 표시 |
| `SearchIndexService`, `SearchIndexSettings` | 앱에 하나인 퀵서치 색인: 실행 뒤 백그라운드 시작, 종료 시 저장, 다시 만들기, 상태 관찰, 제외 폴더 |
| `SpotlightSearch` | `NSMetadataQuery`로 이름·내용 검색(폴더 아래 또는 이 Mac), 찾는 대로 묶음 전달 |
| `Sources/FinderPlus/UI` | 창, 사이드바, 칸, 탭, 탐색 화면, 목록, 경로 바, 검색 막대, 퀵서치 창 |
| `BrowserWindowController` | 창 하나의 `PaneLayout`을 갖고 바꾸는 곳. 탭·분할 메뉴 명령, 활성 칸 추적 |
| `WindowSplitViewController` | 사이드바(접기·너비 조절)와 칸 영역의 분할 |
| `SidebarViewController` | 사이드바(즐겨찾기·위치) 표시와 선택 |
| `PaneAreaViewController` | 분할 트리를 중첩 분할 뷰로 그림. 탭 id별 탐색 화면을 살려 둠 |
| `PaneSplitView` | 분할 노드 하나. 비율대로 배치, 구분선 끌기를 모델에 알림 |
| `PaneViewController` | 칸 하나: 탭 막대 + 선택된 탭의 탐색 화면 |
| `TabBarView`, `TabItemView` | 탭 막대와 탭: 선택, 닫기, 끌어서 순서 바꾸기·다른 칸으로 옮기기 |
| `BrowserViewController` | 탐색 화면 하나(경로 바 + 목록 + 상태). 탭 하나가 이 컨트롤러 하나 |
| `FileListViewController`, `FileListColumns` | 파일 목록과 컬럼 구성, 목록 끌어 놓기(`+DragDrop`) |
| `FileRenameController` | 목록 안에서 이름 변경(확장자 뺀 선택, 검사, 확인, Esc 취소) |
| `BrowserViewController+FileCommands` | 파일·편집·문맥 메뉴의 파일 작업 명령과 메뉴 검사 |
| `FileDragSupport` | 목록·탭·사이드바가 같이 쓰는 파일 끌어 놓기 판정과 커서 표시 |
| `FileOperationErrorPresenter` | 작업 실패를 시트로 알림(엔진의 한국어 메시지) |
| `QuickSearchWindowController` (`QuickSearchViewController`, `QuickSearchResultsView`, `QuickSearchFilterBar`, `QuickSearchStatusBar`) | 퀵서치 창: 입력할 때마다 색인 검색, 종류·정렬, 색인 상태와 권한 안내, 열기·탐색 창에서 보기 |
| `SearchBarView`, `PaneSearchController`, `BrowserViewController+Search` | 칸 안 검색(⌘F): 막대, Spotlight와 색인 결과 합치기, 결과 모드의 목록·상태 줄·명령 |

모델이 유일한 원본이다. 사용자 동작은 `BrowserWindowController.update`로 `PaneLayout`을 바꾸고, 칸 영역은 바뀐 레이아웃과 지금 뷰를 id로 맞춰 바뀐 곳만 다시 그린다.

## 단축키

| 동작 | 키 |
|---|---|
| 열기 | Return, 더블클릭, ⌘↓ |
| 새 탭에서 열기 (폴더) | ⌘-더블클릭, 문맥 메뉴 |
| 오른쪽 분할에서 열기 (폴더) | 문맥 메뉴, 파일 메뉴 |
| 상위 폴더 | ⌘↑ |
| 뒤로 / 앞으로 | Delete 또는 ⌘[ / ⌘] |
| 경로 입력 | ⌘L, 경로 바의 빈 곳 클릭 |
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
| 탭 1–8 / 마지막 탭 | ⌘1–⌘8 / ⌘9 |
| 오른쪽으로 분할 / 아래로 분할 | ⌘\\ / ⌥⌘\\ |
| 칸 닫기 | ⌃⌘W |
| 다음 칸 / 이전 칸 | ⌥⌘→ / ⌥⌘← |
| 칸 크기 균등하게 | ⌥⌘= |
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
| 퀵서치 색인 다시 만들기 | FinderPlus 메뉴 |

탭은 끌어서 순서를 바꾸고, 다른 칸의 탭 막대에 놓으면 그 칸으로 옮긴다. 칸 사이 구분선은 끌어서 크기를 바꾼다.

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
  그 뒤 변경분만 재생), 종료할 때 저장한다. 색인 상태는 퀵서치 창의 상태 줄에만 보인다. 전역 단축키는 7단계에서 붙인다.

터미널 앱 변경(iTerm2 예):

```bash
defaults write local.finderplus.FinderPlus terminalBundleID com.googlecode.iterm2
```

## 목표

**Finder+** = Finder가 하는 것은 전부 된다 + Finder의 불편함을 없앤다 + 추가 기능.

- **동등**: Finder에 있는 기능. 빠지면 Finder로 돌아가게 되므로 선택이 아니라 필수다.
- **플러스**: 불편 해소와 추가 기능. 매 단계에 섞어 넣어 초기부터 쓸 이유를 만든다.

## 로드맵

| 단계 | 동등 (Finder에 있는 것) | 플러스 (불편 해소·추가) |
|---|---|---|
| 1. 뼈대 (완료) | 목록 보기, 탐색, 아이콘, Quick Look | 편집 가능한 경로 바, 터미널 열기, 폴더 우선 정렬, Return으로 열기 |
| 2. 창 구조 (완료) | 사이드바(즐겨찾기·볼륨), 탭, 목록 컬럼 설정 | 자유 리사이징 N분할, 레이아웃 복원 |
| 3. 파일 작업 (완료) | 복사·이동·이름 변경·새 폴더·복제·별칭·압축·휴지통, 드래그앤드롭, 실행 취소 | 잘라내기/붙여넣기(⌘X/⌘V), 작업 큐·진행률·충돌 처리 |
| 4. 검색 (완료) | Spotlight 검색(내용 포함) | 퀵서치: 자체 파일명 인덱스 |
| 5. 보기 | 아이콘·컬럼·갤러리 보기, 썸네일, 보기 옵션(정렬·그룹·크기), 미리보기 패널, 실시간 갱신 | 폴더별 보기 기억, 경로 자동완성 |
| 6. 시스템 연동 | 정보 가져오기, 태그, 공유 메뉴, 다음으로 열기, 빠른 동작·서비스, iCloud 상태, 볼륨 꺼내기, 서버 연결 | |
| 7. 대체 | | 기본 파일 뷰어 등록, 전역 단축키, 로그인 시 실행 |

### 동등이 불가능한 것 (macOS 제약)

- 데스크탑 아이콘 표시: Finder 프로세스가 담당한다.
- Dropbox·OneDrive 등의 동기화 배지와 전용 메뉴: Finder 전용 확장이다.
- 일부 앱의 "Finder에서 보기"는 대체 앱으로 넘어오지 않는다.

## 계획된 모듈

| 단계 | 모듈 | 책임 |
|---|---|---|
| 5 | `DirectoryWatcher` | FSEvents로 열린 폴더 실시간 갱신 |
| 5 | `ViewModeStore` | 폴더별 보기 방식·컬럼 설정 저장 |
| 5 | `ThumbnailCache` | 썸네일 생성과 캐시 |

## 설계 메모

### 퀵서치 (4단계)

Everything처럼 파일명을 즉시 검색한다. APFS에는 NTFS의 MFT·USN 저널에 해당하는 공개 API가 없어 자체 인덱스를 만든다.

- 최초 색인: `getattrlistbulk`로 볼륨을 병렬 순회한다 (이름, 부모, 크기, 수정일).
- 실시간 반영: FSEvents로 변경분만 갱신한다.
- 재실행: 인덱스 스냅샷과 마지막 FSEvents 이벤트 ID를 저장하고, 그 이후 변경분만 재생한다.
- 검색: 이름을 연속 버퍼에 모아 멀티스레드로 부분 문자열을 찾는다.
- Spotlight(`NSMetadataQuery`)는 숨김·시스템 경로가 빠지므로 내용 검색과 칸 안 검색(⌘F)에만 쓴다. 칸 안 이름 검색은 색인 결과도 합친다.
- 전체 디스크 접근 권한이 필요하다(없으면 보호된 폴더를 건너뛰고 퀵서치 창이 안내한다). 외장·네트워크 볼륨은 아직 색인하지 않는다
  (엔진은 볼륨을 건너가지 않는다. 연결 시 루트로 더해 재스캔하는 것은 이후 단계).

### 배포

샌드박스 없이 Developer ID 공증으로 배포한다. Mac App Store 샌드박스에서는 전체 디스크 접근이 사실상 불가능하다.

### 보기 방식을 5단계에 둔 이유

아이콘·갤러리 보기는 썸네일 캐시가 있어야 쓸 만하고, 컬럼 보기는 선택·키보드·드래그 동작을 목록과 별도로 맞춰야 한다.

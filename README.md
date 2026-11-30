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
| `Sources/FinderPlus/App` | 앱 시작, 메인 메뉴 |
| `WorkspaceCoordinator` | 창 복원, 새 창, 상태 저장(변경 시 모아서, 종료 시) |
| `Sources/FinderPlus/Services` | 설정, 외부 앱 실행, Quick Look, 볼륨 감시(`VolumeMonitor`) |
| `Sources/FinderPlus/UI` | 창, 사이드바, 칸, 탭, 탐색 화면, 목록, 경로 바 |
| `BrowserWindowController` | 창 하나의 `PaneLayout`을 갖고 바꾸는 곳. 탭·분할 메뉴 명령, 활성 칸 추적 |
| `WindowSplitViewController` | 사이드바(접기·너비 조절)와 칸 영역의 분할 |
| `SidebarViewController` | 사이드바(즐겨찾기·위치) 표시와 선택 |
| `PaneAreaViewController` | 분할 트리를 중첩 분할 뷰로 그림. 탭 id별 탐색 화면을 살려 둠 |
| `PaneSplitView` | 분할 노드 하나. 비율대로 배치, 구분선 끌기를 모델에 알림 |
| `PaneViewController` | 칸 하나: 탭 막대 + 선택된 탭의 탐색 화면 |
| `TabBarView`, `TabItemView` | 탭 막대와 탭: 선택, 닫기, 끌어서 순서 바꾸기·다른 칸으로 옮기기 |
| `BrowserViewController` | 탐색 화면 하나(경로 바 + 목록 + 상태). 탭 하나가 이 컨트롤러 하나 |
| `FileListViewController`, `FileListColumns` | 파일 목록과 컬럼 구성 |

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

탭은 끌어서 순서를 바꾸고, 다른 칸의 탭 막대에 놓으면 그 칸으로 옮긴다. 칸 사이 구분선은 끌어서 크기를 바꾼다.
창 배치(분할, 탭의 폴더, 활성 칸, 크기, 사이드바, 창 위치)는 종료할 때 저장하고 다음 실행 때 복원한다.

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
| 3. 파일 작업 | 복사·이동·이름 변경·새 폴더·복제·별칭·압축·휴지통, 드래그앤드롭, 실행 취소 | 잘라내기/붙여넣기(⌘X/⌘V), 작업 큐·진행률·충돌 처리 |
| 4. 검색 | Spotlight 검색(내용 포함) | 퀵서치: 자체 파일명 인덱스 |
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
| 3 | `FileOperationQueue` | 복사·이동·휴지통, 진행률, 충돌 처리, 실행 취소 |
| 3 | `PasteboardService` | 잘라내기·복사·붙여넣기 (Finder와 호환) |
| 4 | `FileIndex` | 파일명 인메모리 인덱스, 스냅샷 저장/복원 |
| 4 | `IndexBuilder` | 최초 전체 스캔 |
| 4 | `IndexUpdater` | FSEvents 변경분 반영 |
| 4 | `QuickSearchController` | 전역 단축키, 검색 창, 결과에서 해당 위치로 이동 |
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
- Spotlight(`NSMetadataQuery`)는 숨김·시스템 경로가 빠지므로 내용 검색에만 쓴다.
- 전체 디스크 접근 권한이 필요하다. 외장·네트워크 볼륨은 연결 시 재스캔한다.

### 배포

샌드박스 없이 Developer ID 공증으로 배포한다. Mac App Store 샌드박스에서는 전체 디스크 접근이 사실상 불가능하다.

### 보기 방식을 5단계에 둔 이유

아이콘·갤러리 보기는 썸네일 캐시가 있어야 쓸 만하고, 컬럼 보기는 선택·키보드·드래그 동작을 목록과 별도로 맞춰야 한다.

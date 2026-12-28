# 작업 규칙

로드맵([ROADMAP.md](ROADMAP.md))을 여러 사람이 나눠 구현할 때 지키는 규칙.

## 구조

- `Sources/DachsniffCore`: UI와 무관한 모델·로직. `Foundation`과 시스템 C API만 쓴다. `AppKit`을 import하지 않는다. 단위 테스트 대상.
- `Sources/Dachsniff/App`: 앱 시작, 메뉴.
- `Sources/Dachsniff/Services`: 설정, 시스템 연동(NSWorkspace 등).
- `Sources/Dachsniff/UI`: 뷰와 뷰 컨트롤러.
- 파일 하나에 책임 하나. 파일이 300줄을 넘으면 나눈다.
- 외부 패키지 의존성을 추가하지 않는다. 최소 지원은 macOS 13.

## 코드

- 기존 코드의 스타일을 따른다: `final class`, `private` 기본, `// MARK: -` 구분, 콜백은 `onXxx` 클로저.
- 주석과 사용자에게 보이는 문자열은 한국어. 주석은 "왜"와 계약만 적는다.
- UI에서 무거운 일(디스크 읽기, 색인, 복사)은 백그라운드에서 하고 결과만 메인 스레드에 반영한다.
- 경로의 표시 이름·아이콘·속성(`displayName(atPath:)`, `icon(forFile:)`, `resourceValues`)도 디스크 읽기다. 개인정보 보호 동의가 떠 있거나 응답 없는 볼륨에서는 1분 가까이 멈춘다. 메인 스레드에서는 `FolderDisplayCache`(사이드바)나 `MetadataLookup`(잠깐만 기다리고 자리 표시)을 거친다.
- 저장소(Store)는 저장 위치를 주입받는다. 테스트는 임시 디렉터리나 전용 `UserDefaults` suite를 쓴다.
- 새 경고를 만들지 않는다.
- 실행 파일은 설치된 SDK의 버전으로 기록되어야 한다(`vtool -show-build`의 `sdk`). 옛 버전으로 적히면 macOS가 호환 동작으로 돌려
  새 SDK에서 깨지는 화면이 가려진다. `Package.swift`가 SDK를 링커에 넘기고 `Scripts/build-app.sh`가 결과를 검사한다.
- 바탕은 `dirtyRect`가 아니라 `bounds`로 칠한다. macOS 14 SDK부터 뷰가 그림을 자기 영역으로 자르지 않아 옆 칸을 덮는다.
- 본문을 `Theme.surface`로 칠하는 창은 `titlebarAppearsTransparent`와 `backgroundColor = Theme.surface`도 정한다. 안 그러면 제목 줄만
  시스템 색으로 남는다.
- 창의 바탕·구분선·강조색은 시스템 색 대신 테마의 역할 색(`Theme.chrome`, `.surface`, `.content`, `.sidebar`, `.accent`, `.separator`, `.field`, 선택은 `Theme.selection`)을 쓴다. 동적 색이라 라이트·다크와 테마 변경을 따라간다. 레이어에 넘긴 색(`cgColor`)은 굳으므로 `updateLayer`에서 넘기거나 `ThemeManager.didChangeNotification`을 받아 다시 넘긴다.

## 테스트

- Swift Testing을 쓴다(`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`). 이 환경에는 Xcode가 없어 XCTest는 빌드되지 않는다.
- Core에 넣은 로직에는 테스트를 붙인다. 실제 파일 시스템이 필요하면 임시 디렉터리를 만들고 지운다.
- 뷰 컨트롤러의 동작(선택, 포커스, 문맥 메뉴의 대상, 다시 읽기)은 `Tests/DachsniffUITests`에 넣는다. 모두 `BrowsingUITests`의 확장으로 쓴다. 이 모음은 스냅샷 모드로 돌아 사용자의 설정을 건드리지 않고, 창을 띄우지 않는다.
- 끝내기 전에 `swift build`와 `swift test`가 모두 통과해야 한다.

Command Line Tools에서 `plugin for module 'TestingMacros' not found`가 나오면 설치된 Swift Testing 매크로 경로를 지정해 같은 테스트를 실행한다.

```bash
swift test -Xswiftc -Xfrontend -Xswiftc -load-plugin-library \
  -Xswiftc -Xfrontend -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

파일 작업 엔진이나 볼륨 색인을 고치면 `DACHSNIFF_REALVOLUME=1 swift test --filter RealVolume`도 실행한다. 작은 디스크 이미지를 붙여
USB 디스크에 흔한 형식(ExFAT, FAT32)에서의 파일 작업과 볼륨 색인·꺼내기를 확인하고, 끝나면 떼고 지운다.

임시 트리에서 퀵서치의 색인 후 유휴·변경 처리와 배열 메모리 증가를 측정하려면
`DACHSNIFF_SESSION_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter SearchSessionPerformanceTests`를 단독 실행한다.
최초 색인 완료 후 10초 대기하고 50초 동안 파일 1,000개를 추가한다. 메모리는 색인 배열의 용량과 프로세스 최대 RSS를 구분한다.

두 폴더를 비교하는 속도는
`DACHSNIFF_COMPARE_BENCH=<왼쪽 폴더>:<오른쪽 폴더> swift test -c release -Xswiftc -enable-testing --filter FolderCompareBenchmarkTests`로
잰다. 폴더를 읽기만 하고, 보통 비교와 내용까지 읽는 비교를 차례로 잰다.

용량 변화의 추이를 1년치 기록에서 읽는 속도는
`DACHSNIFF_TREND_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter readsAYearOfRecords`로 잰다.

## UI 확인

화면 녹화 권한 없이 창 모양을 확인하는 개발용 스냅샷이 있다.

```bash
swift build && DACHSNIFF_SNAPSHOT=/tmp/dachsniff.png DACHSNIFF_START_PATH=/Applications "$(swift build --show-bin-path)/Dachsniff"
```

- 창 내용을 PNG로 저장하고 스스로 종료한다. 저장한 PNG를 열어 확인한다.
- 창 제목, 칸별 크기(포인트)와 탭(선택된 탭은 `[ ]`, 활성 칸은 `*`), 분할 비율, 사이드바 상태를 표준 오류에 적는다.
- `DACHSNIFF_SNAPSHOT_DELAY`(초, 기본 1.5)로 대기 시간을 바꾼다.
- `DACHSNIFF_SNAPSHOT_APPEARANCE`를 `light` 또는 `dark`로 주면 그 외관으로 찍는다. 없으면 시스템 설정을 따른다.
- `DACHSNIFF_SNAPSHOT_THEME`에 테마 id(`system`, `dachs`, `graphite`, `forest`, `frost`, `vintage`, `iris`, `glass`)를 주면 어느 시나리오든 그 테마로 찍는다. 없거나 모르는 이름이면 기본 테마다. 외관과 함께 쓴다(예: `DACHSNIFF_SNAPSHOT_THEME=dachs DACHSNIFF_SNAPSHOT_APPEARANCE=dark`). 저장된 테마 설정은 읽지도 쓰지도 않는다.
- `DACHSNIFF_SNAPSHOT_MATERIAL`에 `automatic`, `solid`, `liquid`를 주면 지정한 테마에 그 재질을 적용한다. 생략하면 자동이다.
- `DACHSNIFF_SNAPSHOT_TRANSPARENCY`와 `DACHSNIFF_SNAPSHOT_TINT`는 유리의 투명도와 색 농도(0~100, 기본 60과 30)를 지정한다. 유리 재질로 `system-app`을 실행하면 모양 설정의 두 조절기와 복원 단추도 검증한다(`-glass-controls.png`, `-glass-tinted.png`).
- `DACHSNIFF_SNAPSHOT_MOTION=1`을 주면 스냅샷에서도 탭과 보기 방식 전환 효과를 사용한다. macOS의 동작 줄이기 설정을 따른다.
- `DACHSNIFF_SNAPSHOT_SCENARIO`로 창 배치를 고른다(`App/DebugSnapshotScenario.swift`). `DACHSNIFF_START_PATH`는 첫 탭의 폴더다.

| 시나리오 | 내용 |
|---|---|
| `single` (기본) | 칸 하나, 탭 하나. 첫 실행과 같다. |
| `three-panes` | 왼쪽 칸(탭 3개) + 위아래로 나뉜 오른쪽 칸 둘(탭 2개씩), 비율 0.42/0.58·0.6/0.4, 사이드바 너비 230. 오른쪽 아래 칸이 활성. |
| `commands` | `single`에서 시작해 메뉴 명령과 같은 경로로 새 탭, 사이드바 이동, 오른쪽·아래 분할, 탭 끌어 놓기, 구분선 끌기, 다음 탭을 차례로 한다. |
| `commands-close` | `commands` 뒤에 칸의 마지막 탭을 닫아 칸을 없애고 크기를 균등하게 한다. |
| `sidebar-hidden` | 사이드바를 접은 칸 하나로 띄운 뒤 오른쪽으로 분할한다(칸 하나 → 분할 다시 그리기 확인). |
| `files-rename` | 임시 폴더에서 F2로 이름 변경(확장자 뺀 선택 확인) 뒤 Esc, 새 폴더를 만들어 이름 입력란이 열린 채로 찍는다. |
| `files-cut` | 임시 폴더에서 두 항목을 오려 두고(⌘X) 흐리게 그려진 채로 찍는다. 클립보드와 붙여넣기 메뉴 상태를 적는다. |
| `files-sequence` | 임시 폴더 두 칸에서 복사·이동(⌘C/⌘X → ⌘V)·복제·가상본·압축·휴지통·실행 취소 3번·실행 복귀·이름 변경(확장자 확인, 잘못된 이름)·오류 알림을 메뉴와 같은 명령으로 하고, 부분 실패한 잘라내기에서 나머지 항목만 재시도한다. 단계마다 목록과 디스크 내용을 적는다. |
| `files-drop` | 목록에서 아이콘·이름·펼치기 버튼의 클릭 대상과 한 개·여러 개를 끌 때 내보내는 파일 URL을 확인한다. 같은 두 칸에서 가짜 끌기로 목록(빈 곳, 폴더 행, 자기 자신)·탭·사이드바(행 위, 행 사이)의 놓기 검사·받기를 부른다. |
| `search` | 한국어 이름의 임시 폴더만 색인하고 칸 안 검색(⌘F)을 차례로 한다: 결과·위치·메뉴 켜짐, 복제·휴지통 뒤 결과, ⌘R, 탭마다 따로, Esc로 선택 복귀, 상위 폴더에서 보기, 폴더 열기, 퀵서치의 ⌘Return·폴더 Return. 중간 상태를 `-results.png`, `-quicksearch.png`로 따로 찍는다. 확인은 색인 결과로만 한다(임시 폴더의 Spotlight 결과는 믿을 수 없다). |
| `quick-search` | 탐색 창 없이 퀵서치 창만 띄운다. `DACHSNIFF_START_PATH`(없으면 빈 임시 폴더)만 색인하고 `DACHSNIFF_SNAPSHOT_QUERY`(기본 "보고서")로 찾는다. 사용자 디스크를 색인하지 않게 임시 폴더를 준다. |
| `search-volume` | 퀵서치 창만 띄우고 임시 폴더 하나를 기본 루트로, 그 밖의 임시 폴더를 가짜 볼륨(USB, 네트워크 NAS, Time Machine 백업, 시동 볼륨 자리 `/`)으로 넣는다. 볼륨별 정책 판단, 훑는 동안 상태 줄("USB 색인 중 · 항목 …")과 끝난 뒤 결과, 네트워크 볼륨 켜기·끄기, 제외 폴더(엔진 교체 뒤 다시 넣기), 꺼내기 전 놓기(해제 전까지 다시 넣지 않음), 해제·다시 연결을 적는다. `-scanning.png`, `-volume.png`, `-settings.png`(설정 창 검색 탭), 출력 PNG는 마지막 해제 뒤. |
| `views` | 5단계. 임시 트리(그림, 한글 이름, 숨김 파일)에서 네 보기 방식(⌘1–⌘4)과 선택을 지키는 전환, 폴더별 보기 기억(이동·뒤로·기본값으로 사용·이 폴더 초기화), 목록·아이콘의 그룹, 미리보기 패널, 컬럼 보기의 검색(결과 동안 목록), 숨김 파일, 경로 자동완성. 화면마다 `-list.png`, `-icon.png`, `-gallery.png`, `-column.png`, `-list-grouped.png`, `-icon-grouped.png`, `-preview.png`, `-options.png`, `-completion.png`, `-icon-hidden.png`를 찍는다. |
| `lean` | 임시 트리에서 네 보기의 선택 반전·앞뒤 이동·스크롤 복원과 색인 대기·수동 시작, 트리 복원, 개별 용량 계산과 취소, 새 파일의 용량·검색 반영, 비활성 탭 갱신 보류를 확인한다. |
| `lightweight` | 임시 트리에서 네 보기의 이름·초성 필터, 키 입력, 파일 추가, 선택 복원, 방문 기록, 분할 칸 복사·이동과 이동 취소를 확인한다. |
| `browser-tools` | 임시 트리에서 목록 펼치기·접기, 여러 폴더 열기와 닫은 탭 복원, 최근 항목, 일괄 변경 미리보기, 스마트 폴더 검색을 확인한다. |
| `views-files` | 5단계. 아이콘·컬럼 보기에서 복제(결과 선택)·이름 변경(입력란 위치·선택)·새 폴더·잘라내기·폴더 칸/빈 곳에 놓기·실행 취소를 하고 화면과 디스크를 적는다. |
| `views-live` | 5단계. 앱 몰래 파일을 만들고·이름을 바꾸고·지워 실시간 갱신을 확인한다: 목록의 선택·스크롤 유지와 다시 그린 방식(그대로/행/전체), 숨김 파일만 바뀐 경우, 이름 편집 중의 변경, 아이콘 보기, 컬럼 보기의 앞 컬럼. |
| `system-menus` | 6단계. 태그를 붙인 임시 트리(가짜 볼륨 폴더 "USB", 가짜 iCloud 상태)에서 파일·폴더·여러 항목·빈 곳·볼륨의 문맥 메뉴와 파일·앱·이동·검색·도움말 메뉴(제목·켜짐·단축키, 도움말 메뉴가 마지막이고 `NSApp.helpMenu`인지, 다음으로 열기·공유·태그 점), 목록·아이콘·컬럼·갤러리의 태그 점과 iCloud 배지, ⌘I·⌃⌘I로 연 정보 창, 태그 변경 알림과 xattr 실시간 갱신, 보기 방식마다 서비스 메뉴 제공자, 사이드바 태그 묶음과 태그 검색, 꺼내기(가로챔)와 해제 뒤 탭이 홈으로 가는 것을 적는다. `-list.png`, `-icon.png`, `-column.png`, `-gallery.png`, `-info.png`, `-info-summary.png`, `-sidebar-tag.png`. |
| `system-app` | 7단계. 설정 창(실제 연결, 상태만 읽음)의 네 탭(일반·모양·단축키·검색), 임시 설정으로 메뉴에서 테마·재질 바꾸기(`-liquid.png`·`-solid.png`), "Finder 대신 쓰기" 안내 창(처음 실행에만 뜨는지, 실제 상태 `-setup.png`, 가짜 연결로 할 일 `-setup-todo.png`·다 끝난 상태 `-setup-done.png`), 열기 요청(폴더 열기·Finder에서 보기)이 새 탭으로 열리고 선택되는 것, 마지막 창을 닫아도 앱이 남고 다시 열면 같은 배치로 열리는 것. `-settings-*.png`, `-open-request.png`, `-reopened.png`. |
| `folder-compare` | 임시 폴더 둘(사진 원본, 외장 백업)을 두 칸에 열고 비교 명령을 부른다: 차이 목록, 초성으로 골라 보기, 가장 작은 창, 고른 항목에 따른 단추, 대치 확인 시트(찍고 승낙), 복사 뒤 남는 줄, 실행 취소 뒤 알림, 항목을 탐색 창에서 보기, 차이가 없는 폴더, 내용까지 비교해야 보이는 손상된 파일, 없는 폴더, 한쪽만 고른 창. 단계마다 줄과 단추의 글자를 적고 `-results.png`, `-filtered.png`, `-narrow.png`, `-selected.png`, `-confirm.png`, `-copied.png`, `-undone.png`, `-revealed.png`, `-same.png`, `-contents.png`, `-one-side.png`, `-failed.png`를 찍는다. |
| `folder-size-changes` | 지어낸 1년치 기록으로 용량 변화 창의 상태를 하나씩 찍는다: 꺼짐, 준비 중, 첫날, 범위가 바뀜, 기록 실패, 변화 없음, 오늘 것만 저장 못 함, 변화 있음(전체의 추이 `-changes.png`, 마우스를 올린 `-changes-hover.png`, 폴더를 고른 `-changes-grown.png`·`-changes-selected.png`). 가장 작은 창은 `-small.png`가 붙는다. 이어서 임시 폴더를 색인해 실제 창을 열고(`-real.png`) 표에서 고른 폴더를 탐색 창에서 연 뒤(`-opened.png`) 창을 닫는다. 비교, 열기, 색인 내리기 중 하나라도 안 되면 실패로 끝난다. |
| `tab-drag` | 칸 하나(탭 6개: /Applications, /Library, /System, /usr, /bin, /sbin)에서 가짜 탭 끌기(`DebugDraggingInfo(tabID:)`)로 칸 내용 영역의 자리 판정과 놓기(오른쪽·아래·왼쪽·가운데, 받지 않는 경우), 같은 창 탭 막대, 두 번째 창의 탭 막대·내용 영역으로 옮기기, 끌기가 끝날 때의 입구(`TabDragSession.end`)로 창 안(아무 일 없음)·창 밖(새 창)·탭 하나뿐인 창(창이 옮겨 감) 떼어 내기, 마지막 탭을 내준 창 닫기, 탭 문맥 메뉴(새 창으로 옮기기, 분할해 옮기기)와 메뉴 켜짐을 한다. 단계마다 모든 창의 배치, 탐색 화면이 그대로인지(`=`, 이력·보기 방식), 저장 상태(창 사이 탭 id 겹침, 다시 읽기)를 적는다. `-overlay.png`(놓을 자리 표시), `-window<n>.png`. 시스템 폴더를 읽기만 한다. |

`system-*` 시나리오는 기본 파일 뷰어·로그인 항목·전역 단축키를 등록하지 않고, 아무것도 꺼내거나 연결하지 않으며(꺼내기는
`VolumeEjectCommand.interceptor`로 가로채 해제 알림만 흉내 낸다), 공유 서비스로 보내지 않는다. 스냅샷 모드에서는 Apple 이벤트 처리기와
전역 단축키를 아예 등록하지 않는다. iCloud 상태는 `ItemDecorationController.cloudOverride`로 장식 단계에 가짜로 넣는다.

`views*` 시나리오는 `DACHSNIFF_START_PATH`를 무시하고 스스로 만든 임시 트리에서만 파일을 바꾸며, 종료할 때 트리와 휴지통에 보낸 항목을 지운다.
로그의 경로는 트리 기준 상대 경로다. 보기 부품을 따로 찍는 개발용 스냅샷도 있다: `DACHSNIFF_SNAPSHOT_SCENARIO=stage5-views`
(컬럼 보기·미리보기 패널·보기 옵션·자동완성·복사 충돌 비교, `App/DebugComponentSnapshot.swift`), `DACHSNIFF_VIEW_SNAPSHOT=icon|icon-large|icon-small|icon-grouped|gallery|keys|mouse|big`
(아이콘·갤러리 화면만, `App/ViewModeSnapshot.swift`).

스냅샷 모드에서 퀵서치 색인은 `lean`·`browser-tools`·`search`·`quick-search`·`search-volume`·`folder-size-changes` 시나리오만 만들고, 그 임시 폴더(또는 시작 폴더)만 색인한다. 색인 스냅샷은 읽지도 쓰지도 않는다.
실제 볼륨(`VolumeMonitor`)은 색인에 넘기지 않고(`SearchIndexService`가 무시한다), DiskArbitration 해제 승인도 등록하지 않는다. 볼륨은 `search-volume`이 주는 가짜 목록(임시 폴더)만 쓴다.

`files-*` 시나리오는 `DACHSNIFF_START_PATH`를 무시하고 스스로 만든 임시 폴더에서만 파일을 바꾸며, 종료할 때 그 폴더와
시나리오가 휴지통에 남긴 항목을 지운다. 클립보드는 사용자의 것 대신 이 프로세스만의 이름 붙인 클립보드를 쓴다.

```bash
DACHSNIFF_SNAPSHOT=/tmp/three.png DACHSNIFF_SNAPSHOT_SCENARIO=three-panes DACHSNIFF_SNAPSHOT_APPEARANCE=dark "$(swift build --show-bin-path)/Dachsniff"
```

- 상태 파일과 설정은 프로세스마다 다른 임시 폴더에 두므로 서로 다른 시나리오는 동시에 실행해도 된다. 출력 경로만 다르게 준다.
  단, 휴지통을 쓰는 시나리오(`files-*`, `views*`, `search`, `folder-compare`)는 하나씩 실행한다. 두 프로세스가 같은 이름을 같은 순간에
  휴지통에 넣으면 macOS가 권한 오류를 내거나 한 파일을 잃는다. 한 프로세스 안에서는 생기지 않는다.
- PNG는 레티나 해상도라 크다. 열기 전에 `sips -Z 1200 파일.png`으로 줄인다.
- 상태 파일은 `AppStorage.fileURL(_:)`, 설정은 `AppStorage.defaults`를 쓴다. 스냅샷 모드에서는 이 둘이 임시 위치를 가리킨다.
- 스냅샷 모드에서는 저장된 레이아웃·설정을 읽지도 쓰지도 않게 한다(사용자 설정을 건드리지 않기 위해). 창 배치는 시나리오로만 정하고 `workspace.json`은 읽지도 쓰지도 않는다.
- 그 밖의 방법으로 앱을 띄우거나(`open`), 사용자의 실제 파일을 옮기거나 지우는 검증은 하지 않는다. 파일을 바꾸는 검증은 임시 디렉터리 안에서만 한다.

## 작업 범위와 보고

- 맡은 범위의 파일만 고친다. 범위 밖을 고쳐야 하면 최소한으로 고치고 보고에 적는다.
- 작업은 자기 작업 트리의 브랜치에 커밋한다. 푸시하지 않는다. `main`을 건드리지 않는다.
- 보고에는 다음을 적는다: 바뀐 파일, 다른 사람이 쓸 공개 인터페이스, `swift build`/`swift test` 결과, 하지 못했거나 확인하지 못한 것.

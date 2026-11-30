# 작업 규칙

로드맵(README.md)을 여러 사람이 나눠 구현할 때 지키는 규칙.

## 구조

- `Sources/FinderPlusCore`: UI와 무관한 모델·로직. `Foundation`과 시스템 C API만 쓴다. `AppKit`을 import하지 않는다. 단위 테스트 대상.
- `Sources/FinderPlus/App`: 앱 시작, 메뉴.
- `Sources/FinderPlus/Services`: 설정, 시스템 연동(NSWorkspace 등).
- `Sources/FinderPlus/UI`: 뷰와 뷰 컨트롤러.
- 파일 하나에 책임 하나. 파일이 300줄을 넘으면 나눈다.
- 외부 패키지 의존성을 추가하지 않는다. 최소 지원은 macOS 13.

## 코드

- 기존 코드의 스타일을 따른다: `final class`, `private` 기본, `// MARK: -` 구분, 콜백은 `onXxx` 클로저.
- 주석과 사용자에게 보이는 문자열은 한국어. 주석은 "왜"와 계약만 적는다.
- UI에서 무거운 일(디스크 읽기, 색인, 복사)은 백그라운드에서 하고 결과만 메인 스레드에 반영한다.
- 저장소(Store)는 저장 위치를 주입받는다. 테스트는 임시 디렉터리나 전용 `UserDefaults` suite를 쓴다.
- 새 경고를 만들지 않는다.

## 테스트

- Swift Testing을 쓴다(`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`). 이 환경에는 Xcode가 없어 XCTest는 빌드되지 않는다.
- Core에 넣은 로직에는 테스트를 붙인다. 실제 파일 시스템이 필요하면 임시 디렉터리를 만들고 지운다.
- 끝내기 전에 `swift build`와 `swift test`가 모두 통과해야 한다.

## UI 확인

화면 녹화 권한 없이 창 모양을 확인하는 개발용 스냅샷이 있다.

```bash
swift build && FINDERPLUS_SNAPSHOT=/tmp/finderplus.png FINDERPLUS_START_PATH=/Applications "$(swift build --show-bin-path)/FinderPlus"
```

- 창 내용을 PNG로 저장하고 스스로 종료한다. 저장한 PNG를 열어 확인한다.
- `FINDERPLUS_SNAPSHOT_DELAY`(초, 기본 1.5)로 대기 시간을 바꾼다.
- PNG는 레티나 해상도라 크다. 열기 전에 `sips -Z 1200 파일.png`으로 줄인다.
- 상태 파일은 `AppStorage.fileURL(_:)`, 설정은 `AppStorage.defaults`를 쓴다. 스냅샷 모드에서는 이 둘이 임시 위치를 가리킨다.
- 스냅샷 모드에서는 저장된 레이아웃·설정을 읽지도 쓰지도 않게 한다(사용자 설정을 건드리지 않기 위해).
- 그 밖의 방법으로 앱을 띄우거나(`open`), 사용자의 실제 파일을 옮기거나 지우는 검증은 하지 않는다. 파일을 바꾸는 검증은 임시 디렉터리 안에서만 한다.

## 작업 범위와 보고

- 맡은 범위의 파일만 고친다. 범위 밖을 고쳐야 하면 최소한으로 고치고 보고에 적는다.
- 작업은 자기 작업 트리의 브랜치에 커밋한다. 푸시하지 않는다. `main`을 건드리지 않는다.
- 보고에는 다음을 적는다: 바뀐 파일, 다른 사람이 쓸 공개 인터페이스, `swift build`/`swift test` 결과, 하지 못했거나 확인하지 못한 것.

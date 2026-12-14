# Dachsniff

Finder 옆에서 Finder 대신 쓰는 macOS 파일 매니저.
Finder가 하는 것은 그대로 되고, Finder에서 불편한 것은 고치고, 없는 기능은 더했다.

[소개 페이지](https://bananapanya.com/apps/dachsniff/) · [다운로드](https://github.com/bananapanya/dachsniff/releases/latest) · [후원](https://github.com/sponsors/splatoon-git)

## 기능

- **탭과 N분할**: 창 하나를 자유롭게 나누고 칸마다 탭을 둔다. 탭은 칸·창 사이로 끌어 옮기고, 창 밖으로 끌면 새 창이 된다. 배치는 다음 실행 때 그대로 복원된다.
- **퀵서치(⌥⌘F)**를 처음 열거나 직접 재색인할 때 파일명 색인을 시작한다. 평소 탐색과 현재 폴더 필터(`/`)에는 색인이 필요 없다.
- **폴더 크기**는 퀵서치 색인이 준비되면 목록과 펼친 트리 안에 표시되고 크기순 정렬도 된다. 색인 전에도 크기 칸의 `--`를 누르면 해당 폴더만 계산한다.
- **선택 반전(⌥⌘A)**과 탭별 뒤로·앞으로 이동 시 선택, 스크롤 위치, 펼친 폴더 복원을 지원한다.
- **편집 가능한 경로 바**: 경로를 직접 입력하고 Tab으로 자동완성한다.
- **폴더별 보기 기억**: 보기 방식·정렬·그룹·컬럼을 폴더마다 기억한다.
- **Finder에 있는 것**: 목록·아이콘·컬럼·갤러리 보기, Quick Look, 미리보기 패널, 일괄 이름 변경, 복사·이동·압축·압축 풀기·휴지통과 실행 취소, 스마트 폴더와 최근 항목, 잘라내기/붙여넣기(⌘X/⌘V), Spotlight 검색, 태그, iCloud 상태, 정보 가져오기, 공유, 다음으로 열기, 서버 연결, 볼륨 꺼내기.
- **Finder 대신 쓰기**: 기본 파일 뷰어 등록, 전역 단축키, 로그인 시 실행.
- **모양과 재질**은 설정이나 보기 메뉴에서 바꾼다. 여덟 가지 테마에 라이트·다크와 불투명·리퀴드 글라스 재질을 조합하고, 설정에서 유리의 투명도와 색 농도를 조절할 수 있다.

## 설치

macOS 13 이상, Apple Silicon.

1. [Releases](https://github.com/bananapanya/dachsniff/releases/latest)에서 `Dachsniff-<버전>.dmg`를 내려받아 연다.
2. 창에서 `Dachsniff.app`을 Applications 폴더로 끌어 놓고 실행한다(Apple 공증을 받은 빌드).
   디스크 이미지나 다운로드 폴더에서 바로 실행하면 응용 프로그램 폴더로 옮길지 묻는다. 이미 설치되어 있으면 그 앱을 연다.
3. 퀵서치가 디스크 전체를 찾으려면 시스템 설정 > 개인정보 보호 및 보안 > **전체 디스크 접근 권한**에 Dachsniff를 추가한다.

앱이 6시간마다 새 버전을 확인한다. 탐색 창 오른쪽 위에 다운로드와 검증 상태가 표시된다.
설치 준비가 끝나면 **업데이트** 단추에 버전이, Dock 아이콘에 ↑가 표시된다. 단추를 눌러 지금 설치하거나 다음에 앱을 종료할 때 설치한다.
앱 메뉴의 **업데이트 확인…**으로 직접 확인할 수 있고, 설정 > 일반에서 자동 설치를 끌 수 있다.

소스에서 빌드하려면:

```bash
bash Scripts/build-app.sh
```

```bash
open build/Dachsniff.app
```

## Finder 대신 쓰기

Finder는 끌 수 없으므로 옆에 두고 대신 쓴다. 처음 실행하면 **Finder 대신 쓰기** 안내 창이 한 번 떠서 아래 1·2와
전체 디스크 접근 권한을 차례로 켜게 한다(설정 > 일반 > "Finder 대신 쓰기 안내…"로 다시 연다).

1. 설정(⌘,) > 일반 > **Dachsniff를 기본 파일 뷰어로 등록**: 다른 앱의 "Finder에서 보기"가 Dachsniff로 온다. "Finder로 되돌리기"로 원래대로 돌린다.
   폴더의 기본 앱은 최근 macOS가 바꾸지 못하게 막아서, 다른 앱이 폴더를 열면 계속 Finder가 연다.
2. 설정 > 일반 > **로그인 시 실행**.
3. 설정 > 단축키: 어디서든 Dachsniff나 퀵서치를 부를 전역 단축키를 정한다(기본값 없음).

마지막 창을 닫아도 앱은 떠 있고, Dock 아이콘을 누르면 닫은 창을 그대로 다시 연다.

Finder에 남는 것: 데스크탑 아이콘, Dropbox·OneDrive 같은 Finder 확장의 배지와 메뉴,
"Finder에서 보기"를 자체 구현한 앱, 휴지통 비우기 등 Finder 메뉴의 일부.

## 문서

- [사용 안내](docs/GUIDE.md): 창과 탭, 파일 작업, 검색, 보기, 시스템 연동, 테마
- [단축키](docs/SHORTCUTS.md)
- [목표와 로드맵](docs/ROADMAP.md)
- [개발과 배포](docs/DEVELOPMENT.md): 빌드 옵션, 서명·공증
- [구조](docs/ARCHITECTURE.md): 모듈별 책임, 설계 메모
- [작업 규칙](docs/CONVENTIONS.md): 코드 규칙, 테스트, UI 스냅샷

## 후원

Dachsniff가 쓸모 있었다면 [GitHub Sponsors](https://github.com/sponsors/splatoon-git)로 후원할 수 있다.

## 라이선스

[MIT](LICENSE) © 2026 BananaPanya

# 개발과 배포

## 빌드

```bash
bash Scripts/build-app.sh        # build/Dachsniff.app 생성 (release). Info.plist의 폴더 문서 형식을 확인한다
open build/Dachsniff.app
```

- `bash Scripts/build-app.sh release --register`: 만든 번들을 Launch Services에 다시 알린다(Info.plist를 바꾼 뒤). 폴더 기본 앱은 바꾸지 않는다.
- 서명: 키체인에 Developer ID Application 인증서가 하나면 그것으로 서명하고, 없으면 임시(ad-hoc) 서명한다. `SIGN_IDENTITY`로 정할 수 있다(`-`는 임시 서명).
  로그인 시 실행과 기본 파일 뷰어는 서명된 앱이 `/Applications`에 있어야 안정적으로 동작한다([README 초기 설정](../README.md#초기-설정)).
- 앱 아이콘은 `swift Scripts/generate-app-icon.swift`로 `design/dachsniff/dachsniff-paw.png`에서 다시 만들어 `Resources/Dachsniff.icns`를 커밋한다. macOS 아이콘 규격(1024 중 824)과 어긋나면 macOS가 그림을 줄여 회색 판에 얹는다.
- `bash Scripts/build-app.sh release --notarize`: 다른 Mac에 줄 배포용 빌드. 아래 "배포" 참고.
- Xcode에서 열려면 `open Package.swift`
- 단위 테스트: `swift test` (Swift Testing을 쓰므로 Xcode 없이도 실행된다)
- macOS는 권한을 번들 ID와 팀 ID로 기억한다. Developer ID로 서명하면 다시 빌드해도 그대로고, 임시 서명이면 빌드할 때마다 다시 물을 수 있다.
- 빠른 검색에서 보호된 폴더를 색인하려면 **전체 디스크 접근 권한**이 필요하다
  (시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한에 Dachsniff 추가). 없으면 보호된 폴더(메일, 사파리 등)와
  열 때마다 권한을 묻는 폴더(다른 앱의 데이터 등, `IndexExclusions.promptingPaths`)를 건너뛰고, 빠른 검색 창 상태 줄에
  "읽지 못한 폴더 n개"와 설정 바로가기가 보인다.

UI 확인용 스냅샷 모드와 작업 규칙은 [CONVENTIONS.md](CONVENTIONS.md).

## 배포

샌드박스 없이 Developer ID 공증으로 배포한다. Mac App Store 샌드박스에서는 전체 디스크 접근이 사실상 불가능하다.

공증하지 않은 빌드는 직접 빌드한 Mac에서만 그냥 열린다. 다른 Mac에서 내려받으면 Gatekeeper가 막는다.
배포용은 Developer ID로 서명하고 Apple 공증을 받는다(App Store Connect에 앱을 등록할 필요는 없다).

1. 처음 한 번: Apple 계정에서 앱 암호를 만들고(account.apple.com > 로그인 및 보안 > 앱 암호) 키체인에 공증 프로필로 저장한다.
   `xcrun notarytool store-credentials dachsniff --apple-id <Apple ID> --team-id <팀 ID> --password <앱 암호>`.
   팀 ID는 Developer ID 인증서 이름 끝의 괄호 안 값이다(`security find-identity -v -p codesigning`).
2. `Resources/Info.plist`의 `CFBundleShortVersionString`·`CFBundleVersion`을 올려 `main`에 커밋하고 푸시한다.
3. `bash Scripts/release.sh <릴리스 노트 파일>`: 테스트가 통과하면 공증 빌드를 만들어 GitHub 릴리스(`bananapanya/dachsniff`)로 올린다.
   자동 설치가 켜진 앱은 다음 확인 때 새 버전을 받아 종료 시 설치한다. 사이트의 다운로드 페이지는 몇 분 안에 바뀐다.

릴리스 없이 공증 빌드만 만들려면 `bash Scripts/build-app.sh release --notarize`를 쓴다. 키체인의 Developer ID Application 인증서로 서명(hardened runtime)하고,
   공증을 받아 번들에 붙이고(staple), Gatekeeper 검사(`spctl`)를 한 뒤 `build/Dachsniff-<버전>.zip`과 `build/latest.json`을 만든다.
   인증서가 여러 개면 `SIGN_IDENTITY`, 프로필 이름이 다르면 `NOTARY_PROFILE`로 지정한다.

### 설치 DMG

`bash Scripts/build-dmg.sh [--notarize]`가 `build/Dachsniff.app`을 `build/Dachsniff-<버전>.dmg`로 묶는다. 창에는 배경 그림, 앱,
Applications 바로가기가 있다. 처음 설치는 DMG로, 자동 업데이트는 zip으로 한다(`release.sh`가 둘 다 올린다).

- 창 배치는 dmgbuild(`uvx`로 버전 고정, `brew install uv` 필요)가 `.DS_Store`에 직접 쓴다. Finder 자동화 권한을 묻지 않는다. 설정은 `Scripts/dmg-settings.py`.
- 배경은 `swift Scripts/generate-dmg-background.swift`로 다시 그려 `Resources/dmg/background.tiff`(1x·2x)를 커밋한다. 아이콘 자리·창 크기는 두 파일이 같아야 한다.
- `--notarize`는 공증된 앱(`build-app.sh release --notarize` 뒤)이 든 DMG에 서명하고 공증을 받아 붙인 뒤 `spctl --type open`으로 확인한다.
- 앱은 DMG·다운로드 폴더·격리된 사본(App Translocation)에서 실행되면 응용 프로그램 폴더로 옮길지 묻는다(`LaunchLocationCheck`, `InstallMover`).
  이미 설치된 것이 있으면 그 자리의 것을 바꾸고(실행 중이면 종료시킨 뒤), 같거나 새 버전이 설치되어 있으면 그 앱을 연다. 개발용 빌드 폴더에서는 묻지 않는다.

### 자동 업데이트

앱은 6시간마다 GitHub 최신 릴리스의 `latest.json`(`UpdateClient.releaseFeed`)을 본다. 실패하면 5분 뒤, 다시 실패하면
15분 뒤, 그다음부터는 1시간마다 재시도한다. 잠자기에서 깨어나거나 앱이 활성화될 때도 확인 시각이 지났는지 살핀다.
새 버전이 있으면 zip을 받아 SHA-256, 코드 서명(Developer ID, 번들 ID, 팀 ID), 버전을 확인한다.
설치 직전에 디스크의 앱 버전을 다시 비교하고, "지금 설치하고 다시 열기"를 누르거나 자동 설치가 켜진 채 종료할 때 번들을 바꾼다.

- `latest.json`이 빠진 릴리스는 업데이트를 끊는다. 손으로 올리지 말고 `Scripts/release.sh`를 쓴다.
- 자동 확인과 설치에는 배포용 서명과 쓰기 가능한 응용 프로그램 폴더가 필요하다. 그 외의 앱 번들에서도 직접 버전을 비교할 수 있다.
  0.2.1까지는 이 기능이 없어 한 번은 직접 설치해야 한다.
- 디버그 빌드의 `system-app` 스냅샷은 가짜 버전 9.9.9로 탭 막대 단추, 분할 창의 좁은 표시, 설치 안내 창을 확인한다.
  `-update-download.png`, `-update-ready.png`, `-update-compact.png`, `-update-panel.png`를 저장한다. 서버에 요청하거나 앱을 교체하지 않는다.
- 확인: `DACHSNIFF_UPDATE_FEED=file:///…/latest.json <앱>/Contents/MacOS/Dachsniff`는 창 없이 그 앱 번들을 실제로 업데이트하고
  결과를 찍는다(`UpdateScenario`). 설치된 앱이 아니라 복사본으로 한다.

### 번들 ID

`com.bananapanya.dachsniff`(`AppIdentity`). 번들 ID나 팀 ID를 바꾸면 모든 사용자가 권한을 다시 줘야 하고 자동 업데이트도 끊기므로 바꾸지 않는다.
0.2.1까지는 `local.dachsniff.Dachsniff`였고, 설정은 처음 실행할 때 옮긴다(`BundleIDMigration`). 개인정보 보호 권한과 로그인 항목은 옮길 수 없어
안내 창을 한 번 더 띄운다.

### 권한(entitlement)

hardened runtime에서 따로 필요한 권한(entitlement)은 없다. Apple 이벤트는 받기만 하고(폴더 열기 요청), 다른 앱에 보내지 않는다.

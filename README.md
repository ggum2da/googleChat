# Google Chat for macOS

SwiftUI와 `WKWebView`로 제작한 macOS용 Google Chat 데스크톱 웹앱입니다.

## 주요 기능

- **Google 로그인 및 세션 유지**: macOS Safari 호환 User-Agent 및 기본 쿠키 저장소(`WKWebsiteDataStore.default()`)를 통해 로그인 상태를 유지합니다.
- **외부 링크 분리**: Google Chat 및 Google 인증 페이지는 앱 내에서 열고, 채팅방에 공유된 외부 링크는 macOS 기본 브라우저로 엽니다.
- **파일 업로드 / 다운로드**: macOS 기본 파일 선택/저장 패널(`NSOpenPanel` / `NSSavePanel`)을 지원합니다.
- **macOS 알림 및 Dock 배지**: 웹 알림을 macOS 알림 센터로 전달하며, 읽지 않은 메시지 수를 Dock 아이콘 배지에 표시합니다.
- **설정 및 테마 (`⌘,`)**: 네이티브 앱 UI의 테마 색상(7가지 프리셋)과 화면 모드(시스템 설정 / 라이트 / 다크)를 변경할 수 있습니다.
- **단축키**:
  - `⌘R`: 새로고침
  - `⇧⌘H`: Google Chat 홈으로 이동
  - `⌘[` / `⌘]`: 뒤로 / 앞으로
  - `⌘+` / `⌘-` / `⌘0`: 확대 / 축소 / 원래 크기
  - `⌘,`: 설정 열기
  - `⌘W`: 창 닫기 (앱은 Dock에 유지되어 알림 수신 가능)

---

## 설치 방법

1. 배포 파일 [`dist/GoogleChat-1.0.dmg`](dist/GoogleChat-1.0.dmg)를 더블클릭하여 엽니다.
2. 열린 창에서 **`GoogleChat.app`을 `Applications` 폴더로 드래그**하여 복사합니다.
3. **응용 프로그램(Applications)** 폴더 또는 Spotlight(`⌘ Space`)에서 `GoogleChat`을 실행합니다.

- **지원 환경**: macOS 14.0 (Sonoma) 이상 / Apple Silicon (`arm64`) 및 Intel (`x86_64`) 유니버설 지원

---

## 다른 사람에게 공유하는 방법

1. 프로젝트 폴더의 **`dist/GoogleChat-1.0.dmg`** 파일을 메신저, 클라우드 드라이브, 이메일 등으로 전달합니다.
2. 받는 분은 위 **설치 방법**과 동일하게 `.dmg`를 열어 `Applications` 폴더로 드래그해 설치하면 됩니다.

### 처음 실행 시 보안 경고(Gatekeeper)가 표시되는 경우

이 앱은 Apple Developer ID 공증(Notarization) 없이 로컬 서명으로 빌드되었기 때문에, 다른 Mac에서 처음 실행할 때 **"확인되지 않은 개발자"** 또는 **"열 수 없음"** 경고가 나타날 수 있습니다. 아래 중 한 가지 방법으로 최초 1회 실행을 허용하면 이후에는 정상 실행됩니다.

- **방법 1 (시스템 설정 이용)**:
  1. 앱 실행 시 경고가 뜨면 **완료** 또는 **취소**를 누릅니다.
  2. **시스템 설정 > 개인정보 보호 및 보안**으로 이동합니다.
  3. 하단의 *"GoogleChat"이(가) 차단됨* 옆의 **확인 없이 열기**를 클릭합니다.

- **방법 2 (터미널 명령어 이용)**:
  ```bash
  xattr -cr /Applications/GoogleChat.app
  ```

---

## 소스 코드에서 직접 빌드하기

Xcode에서 [`GoogleChat.xcodeproj`](GoogleChat.xcodeproj)를 열어 실행(`⌘R`)하거나, 터미널에서 아래 명령어로 빌드할 수 있습니다.

```bash
xcodebuild -project GoogleChat.xcodeproj \
  -scheme GoogleChat \
  -configuration Release \
  -derivedDataPath .build \
  build
```

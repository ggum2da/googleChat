# Google Chat for macOS — Firebase Analytics 이벤트 정의서

> 개인정보(PII: 사용자 이름, 이메일, 채팅 메시지 본문 등)는 일절 수집하지 않으며, 앱 사용성 및 배포 안정화 진단을 위한 비식별 이벤트만 전송합니다.

---

## 1. 초기화 및 디버그 설정

- **초기화 위치**: `GoogleChatApp.swift` (`AppDelegate.applicationDidFinishLaunching`)
  - 번들 내 `GoogleService-Info.plist`가 존재하고 `FirebaseApp.app() == nil`일 때 `FirebaseApp.configure()` 호출
- **전송 헬퍼**: `AnalyticsService.swift`
  - `FirebaseApp.app() != nil`인 경우에만 `Analytics.logEvent(_:parameters:)` 호출
- **디버그 모드 (DebugView)**:
  - Xcode `GoogleChat` 스킴(`Arguments Passed On Launch`)에 `-FIRAnalyticsDebugEnabled`가 설정되어 있어, 로컬 실행 시 Firebase Console의 **Analytics > DebugView**에서 실시간 이벤트를 확인할 수 있습니다.

---

## 2. 커스텀 이벤트 목록 요약

| 이벤트 이름 (`event`) | 설명 | 주요 파라미터 (`key`) | 수집 위치 |
| :--- | :--- | :--- | :--- |
| `nav_select` | 상단 툴바/메뉴 탐색 클릭 | `destination` | `WebViewController.swift` |
| `notification_setting_change` | 푸시 알림 설정 변경 | `setting`, `enabled` | `NotificationBridge.swift` |
| `notification_click` | 알림 배너 클릭 후 채팅방 이동 결과 | `method` | `NotificationBridge.swift` |
| `theme_change` | 테마 색상 / 화면 모드 변경 | `type`, `value` | `ThemeManager.swift` |
| `weather_toggle` | 네비게이션 바 날씨 효과 ON/OFF | `enabled` | `WeatherService.swift` |
| `weather_location_source` | 날씨 조회에 사용된 위치 소스 | `source` | `WeatherService.swift` |
| `update_check` | 인앱 업데이트 확인 결과 | `result`, `user_initiated` | `UpdaterService.swift` |
| `update_install` | 인앱 업데이트 설치 시작/취소 | `action`, `version` | `UpdaterService.swift` |
| `update_error` | 업데이트 확인/설치 중 오류 발생 | `stage`, `message` | `UpdaterService.swift` |
| `auth_state` | Google 로그인 세션 상태 전환 | `state` | `WebViewController.swift` |

---

## 3. 이벤트별 상세 키/값 정의

### 3.1 탐색 (`nav_select`)
상단 툴바 또는 메뉴바에서 주요 탐색 기능을 클릭했을 때 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `destination` | String | `home` | Google Chat 홈으로 이동 |
| | | `calendar` | Google 캘린더 열기 |
| | | `meeting_room` | 회의실 예약 페이지 열기 |
| | | `open_in_browser` | 현재 페이지를 기본 브라우저에서 열기 |

---

### 3.2 알림 설정 변경 (`notification_setting_change`)
앱 설정(`⌘,`)에서 푸시 알림 관련 토글을 변경했을 때 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `setting` | String | `notifications_enabled` | 푸시 알림 전체 사용 ON/OFF |
| | | `show_message_preview` | 알림 배너 메시지 본문 표시 ON/OFF |
| `enabled` | String | `true` / `false` | 변경된 활성화 여부 |

---

### 3.3 알림 배너 클릭 이동 (`notification_click`)
macOS 알림 배너를 클릭했을 때 해당 채팅방으로 자동 이동한 방식 또는 실패 여부를 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `method` | String | `onclick` | 웹 알림 콜백(`onclick`)을 통해 직접 이동 |
| | | `id_match` | 스페이스/채팅방 ID 매칭으로 이동 |
| | | `url_match` | 알림 메타데이터 URL 매칭으로 이동 |
| | | `title_match` | 채팅방 제목 매칭으로 이동 |
| | | `iframe_dispatched` | iframe 내부 컨텍스트로 이동 명령 전달 |
| | | `failed` | 매칭되는 채팅방을 찾지 못해 이동 실패 |

---

### 3.4 테마 및 화면 모드 (`theme_change`)
앱 설정에서 테마 강조 색상이나 라이트/다크 화면 모드를 변경했을 때 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `type` | String | `color` | 테마 강조 색상 변경 |
| | | `appearance` | 화면 모드(라이트/다크/시스템) 변경 |
| `value` | String | `green`, `orange`, `pink`, `purple`, `blue` | `type == "color"`일 때 선택된 색상 프리셋 |
| | | `system`, `light`, `dark` | `type == "appearance"`일 때 선택된 화면 모드 |

---

### 3.5 날씨 효과 토글 (`weather_toggle`)
상단 네비게이션 바 날씨 효과 표시 여부를 변경했을 때 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `enabled` | String | `true` / `false` | 날씨 효과 활성화 여부 |

---

### 3.6 날씨 위치 조회 방식 (`weather_location_source`)
날씨 정보를 가져올 때 사용된 위치 조회 방식을 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `source` | String | `gps` | macOS 위치 서비스(`CoreLocation`)로 조회 |
| | | `ip_fallback` | 위치 권한 거부/제한 또는 실패 시 IP 기반 보조 조회 |

---

### 3.7 업데이트 확인 (`update_check`)
앱 진입(Cold/Warm/Foreground) 또는 수동 확인 시 GitHub Releases 기반 업데이트 확인 결과를 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `result` | String | `up_to_date` | 현재 최신 버전 사용 중 |
| | | `available` | 새 버전 업데이트 가능 |
| | | `error` | 업데이트 확인 중 네트워크/파싱 오류 발생 |
| `user_initiated` | String | `true` / `false` | 사용자가 직접 메뉴에서 확인했는지 여부 |

---

### 3.8 업데이트 설치 (`update_install`)
업데이트 창에서 설치를 시작하거나 취소했을 때 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `action` | String | `started` | 지금 업데이트 및 재시작 클릭 |
| | | `cancelled` | 설치 취소 |
| `version` | String | 예: `"1.2.16"` | 대상 릴리즈 버전 문자열 |

---

### 3.9 업데이트 오류 (`update_error`)
업데이트 확인 또는 DMG 다운로드/설치 과정에서 오류가 발생했을 때 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `stage` | String | `check` | 최신 버전 확인 단계에서 오류 |
| | | `install` | 다운로드/마운트/설치 단계에서 오류 |
| `message` | String | 오류 설명 (최대 100자) | `localizedDescription` 앞 100자 절단 문자열 |

---

### 3.10 로그인 세션 상태 (`auth_state`)
웹뷰 탐색 완료 후 Google 로그인 세션 상태를 판별했을 때 기록합니다.

| 파라미터 키 | 타입 | 가능한 값 | 의미 |
| :--- | :--- | :--- | :--- |
| `state` | String | `authenticated` | `chat.google.com` / `calendar.google.com` 인증 완료 상태 |
| | | `needs_login` | 세션 만료 등으로 Google 로그인 화면으로 전환됨 |

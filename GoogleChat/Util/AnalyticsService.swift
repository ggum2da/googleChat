import FirebaseAnalytics
import FirebaseCore
import Foundation

/// 개인정보(PII)를 제외한 비식별 앱 사용성·오류 지표를 Firebase Analytics로 전송하는 헬퍼
enum AnalyticsService {
    /// Firebase가 초기화된 상태에서만 이벤트를 안전하게 기록함
    private static func log(_ name: String, parameters: [String: Any]? = nil) {
        guard FirebaseApp.app() != nil else { return }
        Analytics.logEvent(name, parameters: parameters)
    }

    /// 상단 툴바 및 메뉴 탐색 클릭 빈도 (`home`, `calendar`, `meeting_room`, `open_in_browser`)
    static func logNavigation(_ destination: String) {
        log("nav_select", parameters: ["destination": destination])
    }

    /// 푸시 알림 설정 변경 (`notifications_enabled`, `show_message_preview`)
    static func logNotificationSetting(_ setting: String, enabled: Bool) {
        log("notification_setting_change", parameters: [
            "setting": setting,
            "enabled": enabled ? "true" : "false"
        ])
    }

    /// 알림 배너 클릭 시 채팅방 자동 이동 결과 (`onclick`, `id_match`, `url_match`, `title_match`, `iframe_dispatched`, `failed`)
    static func logNotificationClick(method: String) {
        log("notification_click", parameters: ["method": method])
    }

    /// 테마 색상 또는 화면 모드 변경 (`color`, `appearance`)
    static func logThemeChange(type: String, value: String) {
        log("theme_change", parameters: [
            "type": type,
            "value": value
        ])
    }

    /// 날씨 효과 ON/OFF 토글
    static func logWeatherToggle(enabled: Bool) {
        log("weather_toggle", parameters: ["enabled": enabled ? "true" : "false"])
    }

    /// 날씨 위치 조회 방식 (`gps` vs `ip_fallback`)
    static func logWeatherLocationSource(_ source: String) {
        log("weather_location_source", parameters: ["source": source])
    }

    /// 인앱 업데이트 확인 결과 (`up_to_date`, `available`, `error`)
    static func logUpdateCheck(result: String, userInitiated: Bool) {
        log("update_check", parameters: [
            "result": result,
            "user_initiated": userInitiated ? "true" : "false"
        ])
    }

    /// 인앱 업데이트 설치 진행 (`started`, `cancelled`)
    static func logUpdateInstall(action: String, version: String) {
        log("update_install", parameters: [
            "action": action,
            "version": version
        ])
    }

    /// 인앱 업데이트 확인/설치 중 발생한 오류 (`check`, `install`)
    static func logUpdateError(stage: String, message: String) {
        let trimmed = String(message.prefix(100))
        log("update_error", parameters: [
            "stage": stage,
            "message": trimmed
        ])
    }

    /// 로그인 세션 상태 전환 (`authenticated`, `needs_login`)
    static func logAuthState(_ state: String) {
        log("auth_state", parameters: ["state": state])
    }
}

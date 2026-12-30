import AppKit
import Foundation
import UserNotifications
import WebKit

/// 웹페이지의 `Notification` API와 읽지 않은 메시지 수(`document.title`)를 macOS 알림 센터 및 Dock 배지로 연결하는 브릿지
@MainActor
final class NotificationBridge: NSObject, ObservableObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate, WebViewFeatureBridge {
    static let shared = NotificationBridge()

    static let notificationHandlerName = "googleChatNotification"
    static let badgeHandlerName = "googleChatBadge"
    private static let notificationsEnabledDefaultsKey = "notificationsEnabled"
    private static let showPreviewDefaultsKey = "notificationShowMessagePreview"

    @Published private(set) var lastStatusMessage: String = "확인 중..."
    /// 앱 내 푸시(로컬) 알림 기능 활성화 여부
    @Published var isNotificationsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isNotificationsEnabled, forKey: Self.notificationsEnabledDefaultsKey)
            AnalyticsService.logNotificationSetting("notifications_enabled", enabled: isNotificationsEnabled)
        }
    }
    /// 알림 배너에 실제 메시지 본문을 표시할지 여부 (`false`이면 내용 가리기)
    @Published var showMessagePreview: Bool {
        didSet {
            UserDefaults.standard.set(showMessagePreview, forKey: Self.showPreviewDefaultsKey)
            AnalyticsService.logNotificationSetting("show_message_preview", enabled: showMessagePreview)
        }
    }
    /// 알림 클릭 시 자바스크립트 클릭 이벤트를 전달할 대상 웹뷰
    weak var webView: WKWebView?
    private var lastUnreadCount: Int = 0
    private var lastDirectNotificationAt: Date = .distantPast
    private var titleBadgeText: String?
    private var appBadgeCount: Int?
    private var pendingNotificationCount: Int = 0
    private var activeObserver: NSObjectProtocol?

    private override init() {
        if UserDefaults.standard.object(forKey: Self.notificationsEnabledDefaultsKey) == nil {
            self.isNotificationsEnabled = true
        } else {
            self.isNotificationsEnabled = UserDefaults.standard.bool(forKey: Self.notificationsEnabledDefaultsKey)
        }
        if UserDefaults.standard.object(forKey: Self.showPreviewDefaultsKey) == nil {
            self.showMessagePreview = true
        } else {
            self.showMessagePreview = UserDefaults.standard.bool(forKey: Self.showPreviewDefaultsKey)
        }
        super.init()
    }

    /// macOS 로컬 알림 권한을 요청하고 알림 델리게이트를 등록함
    func configureNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            Task { @MainActor in
                await self.refreshNotificationStatus()
            }
        }
        if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.pendingNotificationCount = 0
                    self.refreshDockBadge()
                }
            }
        }
    }

    /// 현재 macOS 알림 센터의 권한 및 배너 허용 상태를 조회함
    func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let authText: String
        switch settings.authorizationStatus {
        case .authorized: authText = "허용됨"
        case .denied: authText = "거부됨"
        case .notDetermined: authText = "미결정"
        case .provisional: authText = "임시 허용"
        default: authText = "알 수 없음"
        }
        let bannerText = settings.alertSetting == .enabled ? "배너 켜짐" : "배너 꺼짐"
        lastStatusMessage = "권한: \(authText) · \(bannerText)"
    }

    /// 설정 창에서 macOS 우측 상단 배너 동작을 직접 확인하기 위한 테스트 알림 발송
    func sendTestNotification() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let content = UNMutableNotificationContent()
        content.title = "Google Chat 알림 테스트"
        content.body = showMessagePreview
            ? "우측 상단 배너와 소리가 정상 동작합니다."
            : "새 메시지가 도착했습니다."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "googlechat-test-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        center.add(request) { error in
            Task { @MainActor in
                if let error {
                    self.lastStatusMessage = "발송 오류: \(error.localizedDescription)"
                } else {
                    await self.refreshNotificationStatus()
                }
            }
        }
    }

    /// 모든 프레임에 주입되어 웹 `Notification`, `ServiceWorkerRegistration.showNotification`, `permissions.query`, `<title>` 변경을 감지하는 자바스크립트
    var userScript: WKUserScript {
        let configJSON = WebScriptLoader.jsonString([
            "notificationHandler": Self.notificationHandlerName,
            "badgeHandler": Self.badgeHandlerName
        ]) ?? "{}"
        let source = "window.__gcNotifConfig = \(configJSON);\n" + WebScriptLoader.loadJS("notification_hook")
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    var userScripts: [WKUserScript] { [userScript] }

    var scriptMessageHandlers: [(name: String, handler: WKScriptMessageHandler)] {
        [
            (Self.notificationHandlerName, self),
            (Self.badgeHandlerName, self)
        ]
    }

    func attach(to webView: WKWebView) {
        self.webView = webView
    }

    // MARK: - WKScriptMessageHandler

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let name = message.name
        let body = message.body as? [String: Any]
        Task { @MainActor in
            self.handleMessage(name: name, payload: body)
        }
    }

    private func handleMessage(name: String, payload: [String: Any]?) {
        guard let payload else { return }

        if name == Self.notificationHandlerName {
            guard isNotificationsEnabled else { return }
            lastDirectNotificationAt = Date()
            let isViewingSameRoom = (payload["isViewingSameRoom"] as? Bool) ?? false
            if isViewingSameRoom && NSApp.isActive {
                return
            }
            pendingNotificationCount += 1
            refreshDockBadge()

            let notifId = (payload["notifId"] as? String) ?? ""
            let title = (payload["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedTitle = (title?.isEmpty == false ? title! : "Google Chat")
            let body = (payload["body"] as? String) ?? ""
            let tag = (payload["tag"] as? String) ?? ""
            let dataStr = (payload["data"] as? String) ?? ""
            let uniqueIdentifier = tag.isEmpty ? UUID().uuidString : "\(tag)-\(UUID().uuidString)"
            postLocalNotification(
                title: resolvedTitle,
                body: body,
                identifier: uniqueIdentifier,
                userInfo: [
                    "notifId": notifId,
                    "title": resolvedTitle,
                    "tag": tag,
                    "data": dataStr
                ]
            )
        } else if name == Self.badgeHandlerName {
            if let badgeNumber = payload["badgeCount"] as? NSNumber {
                let count = badgeNumber.intValue
                appBadgeCount = count
                if count == 0 {
                    pendingNotificationCount = 0
                }
                refreshDockBadge()
            } else if let title = payload["title"] as? String {
                updateDockBadge(from: title)
            }
        }
    }

    private func postLocalNotification(
        title: String,
        body: String,
        identifier: String,
        userInfo: [AnyHashable: Any] = [:]
    ) {
        guard isNotificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = showMessagePreview ? body : "새 메시지가 도착했습니다."
        content.userInfo = userInfo

        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                Task { @MainActor in
                    self.lastStatusMessage = "알림 오류: \(error.localizedDescription)"
                }
            }
        }
    }

    /// 페이지 타이틀의 `(N)` 패턴을 파싱해 Dock 아이콘 배지 숫자를 갱신하고, 웹 알림 누락 시 보조 알림을 띄움
    private func updateDockBadge(from title: String) {
        let pattern = #"\((\d+\+?)\)"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let range = Range(match.range(at: 1), in: title) {
            let badgeText = String(title[range])
            titleBadgeText = badgeText

            let numericCount = Int(badgeText.replacingOccurrences(of: "+", with: "")) ?? 0
            if numericCount > lastUnreadCount && Date().timeIntervalSince(lastDirectNotificationAt) > 2.5 {
                postLocalNotification(
                    title: "Google Chat",
                    body: "읽지 않은 새 메시지가 \(badgeText)개 있습니다.",
                    identifier: "googlechat-unread-\(UUID().uuidString)"
                )
            }
            lastUnreadCount = numericCount
        } else {
            titleBadgeText = nil
            if lastUnreadCount > 0 {
                pendingNotificationCount = 0
            }
            lastUnreadCount = 0
        }
        refreshDockBadge()
    }

    /// `setAppBadge`, 페이지 타이틀 `(N)`, 수신 알림 횟수를 종합해 Dock 아이콘 배지를 갱신함
    private func refreshDockBadge() {
        let label: String?
        if let appBadgeCount, appBadgeCount > 0 {
            label = "\(appBadgeCount)"
        } else if let titleBadgeText {
            label = titleBadgeText
        } else if pendingNotificationCount > 0 {
            label = "\(pendingNotificationCount)"
        } else {
            label = nil
        }

        NSApp.dockTile.badgeLabel = label
        NSApp.dockTile.display()
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    /// 사용자가 macOS 알림 배너를 클릭했을 때 앱 창을 활성화하고 해당 채팅방으로 이동시킴
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let notifId = userInfo["notifId"] as? String ?? ""
        let title = userInfo["title"] as? String ?? ""
        let tag = userInfo["tag"] as? String ?? ""
        let dataStr = userInfo["data"] as? String ?? ""
        
        Task { @MainActor in
            self.pendingNotificationCount = 0
            self.refreshDockBadge()
            NSApp.unhide(nil)
            if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                if window.isMiniaturized {
                    window.deminiaturize(nil)
                }
                window.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            self.triggerNotificationClickInWebView(notifId: notifId, title: title, tag: tag, data: dataStr)
            completionHandler()
        }
    }

    /// 웹뷰에 저장된 `Notification` 클릭 핸들러를 호출하거나 대화 목록에서 해당 채팅방을 찾아 클릭함
    private func triggerNotificationClickInWebView(notifId: String, title: String, tag: String, data: String) {
        guard let webView else { return }
        let args = [notifId, title, tag, data]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: args),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            return
        }
        let script = """
        (function(args) {
            if (typeof window.__triggerGoogleChatNotificationClick === 'function') {
                return window.__triggerGoogleChatNotificationClick(args[0], args[1], args[2], args[3]);
            }
            return 'failed';
        })(\(jsonString));
        """
        webView.evaluateJavaScript(script) { result, _ in
            let method = (result as? String) ?? "failed"
            Task { @MainActor in
                AnalyticsService.logNotificationClick(method: method)
            }
        }
    }
}

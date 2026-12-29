import AppKit
import Foundation
import UserNotifications
import WebKit

/// 웹페이지의 `Notification` API와 읽지 않은 메시지 수(`document.title`)를 macOS 알림 센터 및 Dock 배지로 연결하는 브릿지
@MainActor
final class NotificationBridge: NSObject, ObservableObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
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
        let source = """
        (function() {
            if (window.__googleChatBridgeInstalled) return;
            window.__googleChatBridgeInstalled = true;

            window.__gcNotifMap = window.__gcNotifMap || {};
            let __gcNotifSeq = 0;
            function nextNotifId() {
                __gcNotifSeq += 1;
                return 'gc-' + Date.now() + '-' + __gcNotifSeq + '-' + Math.random().toString(36).slice(2, 7);
            }

            function isCurrentActiveChatRoom(title, tag, dataStr) {
                let targetDoc = document;
                let targetHref = window.location.href || '';
                try {
                    if (window.top && window.top.document) {
                        targetDoc = window.top.document;
                        targetHref = window.top.location.href || targetHref;
                    }
                } catch (e) {}

                const cleanTitle = String(title || '').trim();
                const idSource = [String(tag || '').trim(), String(dataStr || '').trim()].filter(Boolean).join(' ');

                // 1. URL 또는 현재 선택된 사이드바 항목의 고유 ID와 일치하는지 확인
                const selectedNav = Array.from(targetDoc.querySelectorAll(
                    '[role="navigation"] [aria-selected="true"], [role="navigation"] [aria-current="page"], div[jsname="j19Rqc"] [aria-selected="true"]'
                ));
                if (idSource) {
                    const idTokens = idSource
                        .split(/[\\/:|\\s,"'{}\\[\\]]+/)
                        .filter(p => p.length >= 6 && !/^(https?|chat\\.google\\.com|google\\.com)$/i.test(p));
                    if (idTokens.some(part => targetHref.includes(part))) {
                        return true;
                    }
                    for (const el of selectedNav) {
                        const groupId = el.getAttribute('data-group-id') || '';
                        const jsdata = el.getAttribute('jsdata') || '';
                        const href = el.getAttribute('href') || (el.querySelector('a') ? (el.querySelector('a').getAttribute('href') || '') : '');
                        const combined = groupId + ' ' + jsdata + ' ' + href;
                        if (idTokens.some(part => combined.includes(part))) {
                            return true;
                        }
                    }
                }

                // 2. 알림 제목(발신자/방 이름)이 현재 열려 있는 방 헤더, 선택된 목록, 또는 문서 제목과 일치하는지 확인
                if (cleanTitle && cleanTitle.toLowerCase() !== 'google chat') {
                    const variants = Array.from(new Set(
                        [cleanTitle].concat(cleanTitle.split(/\\s*[-:|,()]\\s*/))
                            .map(v => v.trim().toLowerCase())
                            .filter(v => v.length >= 2 && v !== 'google chat')
                    ));

                    for (const el of selectedNav) {
                        const label = (el.getAttribute('aria-label') || '').toLowerCase();
                        const text = (el.innerText || '').toLowerCase();
                        if (variants.some(v => label.includes(v) || text.includes(v))) {
                            return true;
                        }
                    }

                    const headers = Array.from(targetDoc.querySelectorAll('[role="main"] h1, [role="main"] [role="heading"]'));
                    for (const h of headers) {
                        const text = (h.innerText || '').trim().toLowerCase();
                        if (text && variants.some(v => text === v || text.includes(v))) {
                            return true;
                        }
                    }

                    const pageTitle = (targetDoc.title || '')
                        .replace(/^\\(\\d+\\+?\\)\\s*/, '')
                        .replace(/\\s*-\\s*Google Chat$/i, '')
                        .trim()
                        .toLowerCase();
                    if (pageTitle && pageTitle !== 'google chat' && variants.some(v => pageTitle === v || pageTitle.includes(v))) {
                        return true;
                    }
                }
                return false;
            }

            function postNativeNotification(title, options, notifId) {
                const opts = options || {};
                let dataStr = '';
                try {
                    if (opts.data !== undefined && opts.data !== null) {
                        dataStr = typeof opts.data === 'string' ? opts.data : JSON.stringify(opts.data);
                        if (dataStr.length > 2048) dataStr = dataStr.slice(0, 2048);
                    }
                } catch (e) {}
                let isViewingSameRoom = false;
                try {
                    isViewingSameRoom = isCurrentActiveChatRoom(title, opts.tag, dataStr);
                } catch (e) {}
                try {
                    window.webkit.messageHandlers.\(Self.notificationHandlerName).postMessage({
                        notifId: String(notifId || ''),
                        title: String(title || 'Google Chat'),
                        body: String(opts.body || ''),
                        tag: String(opts.tag || ''),
                        data: dataStr,
                        isViewingSameRoom: isViewingSameRoom
                    });
                } catch (e) {}
            }

            class NativeNotification {
                static permission = 'granted';
                static maxActions = 2;
                static requestPermission(callback) {
                    if (typeof callback === 'function') {
                        try { callback('granted'); } catch (e) {}
                    }
                    return Promise.resolve('granted');
                }
                constructor(title, options = {}) {
                    this.title = title || 'Google Chat';
                    this.body = options.body || '';
                    this.tag = options.tag || '';
                    this.icon = options.icon || '';
                    this.data = options.data || null;
                    this.onclick = null;
                    this.onclose = null;
                    this.onerror = null;
                    this.onshow = null;
                    this._listeners = { click: [], show: [], close: [], error: [] };
                    this._notifId = nextNotifId();

                    const keys = Object.keys(window.__gcNotifMap);
                    if (keys.length > 200) {
                        delete window.__gcNotifMap[keys[0]];
                    }
                    window.__gcNotifMap[this._notifId] = this;

                    postNativeNotification(this.title, options, this._notifId);
                    setTimeout(() => {
                        this._emit('show');
                    }, 0);
                }
                _emit(type) {
                    const event = new Event(type);
                    const handler = this['on' + type];
                    let invoked = false;
                    if (typeof handler === 'function') {
                        invoked = true;
                        try { handler.call(this, event); } catch (e) {}
                    }
                    const list = this._listeners[type] || [];
                    for (const fn of list.slice()) {
                        invoked = true;
                        try {
                            if (typeof fn === 'function') fn.call(this, event);
                            else if (fn && typeof fn.handleEvent === 'function') fn.handleEvent(event);
                        } catch (e) {}
                    }
                    return invoked;
                }
                close() {
                    this._emit('close');
                }
                addEventListener(type, listener) {
                    if (!listener) return;
                    if (!this._listeners[type]) this._listeners[type] = [];
                    if (!this._listeners[type].includes(listener)) {
                        this._listeners[type].push(listener);
                    }
                }
                removeEventListener(type, listener) {
                    if (!this._listeners[type]) return;
                    this._listeners[type] = this._listeners[type].filter(fn => fn !== listener);
                }
                dispatchEvent(event) {
                    if (!event || !event.type) return true;
                    this._emit(event.type);
                    return true;
                }
            }

            try {
                Object.defineProperty(window, 'Notification', {
                    value: NativeNotification,
                    writable: false,
                    configurable: true
                });
            } catch (e) {
                window.Notification = NativeNotification;
            }

            if (navigator.permissions && typeof navigator.permissions.query === 'function') {
                const origQuery = navigator.permissions.query.bind(navigator.permissions);
                navigator.permissions.query = function(desc) {
                    if (desc && desc.name === 'notifications') {
                        return Promise.resolve({
                            name: 'notifications',
                            state: 'granted',
                            status: 'granted',
                            onchange: null,
                            addEventListener: function() {},
                            removeEventListener: function() {}
                        });
                    }
                    return origQuery(desc);
                };
            }

            if (typeof ServiceWorkerRegistration !== 'undefined' && ServiceWorkerRegistration.prototype) {
                ServiceWorkerRegistration.prototype.showNotification = function(title, options) {
                    postNativeNotification(title, options, nextNotifId());
                    return Promise.resolve();
                };
            }

            function tryNavigateToChatRoom(title, tag, dataStr) {
                const cleanTitle = (title || '').trim();
                const cleanTag = (tag || '').trim();
                const cleanData = (dataStr || '').trim();
                const idSource = [cleanTag, cleanData].filter(Boolean).join(' ');

                const candidates = Array.from(document.querySelectorAll(
                    '[role="navigation"] [role="listitem"], [role="navigation"] [role="treeitem"], div[jsname="j19Rqc"] [role="listitem"], [data-group-id]'
                ));

                // 1. tag / options.data 내 고유 ID(스페이스·DM ID)로 우선 탐색 (방 이름 변경에도 유지)
                if (idSource && candidates.length > 0) {
                    const idTokens = idSource
                        .split(/[\\/:|\\s,"'{}\\[\\]]+/)
                        .filter(p => p.length >= 6 && !/^(https?|chat\\.google\\.com|google\\.com)$/i.test(p));
                    for (const el of candidates) {
                        const groupId = el.getAttribute('data-group-id') || '';
                        const jsdata = el.getAttribute('jsdata') || '';
                        const dataId = el.getAttribute('data-id') || el.getAttribute('id') || '';
                        const href = el.getAttribute('href') || (el.querySelector('a') ? (el.querySelector('a').getAttribute('href') || '') : '');
                        const combined = groupId + ' ' + jsdata + ' ' + dataId + ' ' + href;
                        if (idTokens.some(part => combined.includes(part))) {
                            el.click();
                            return 'id_match';
                        }
                    }
                }

                // 2. 가상 스크롤 등으로 DOM에 없지만 options.data에 Google Chat 방 URL이 직접 포함된 경우 이동
                const urlMatch = idSource.match(/https:\\/\\/chat\\.google\\.com\\/(?:u\\/\\d+\\/)?(?:room|dm|chat|app)\\/[^\\s"'}]+/i);
                if (urlMatch && urlMatch[0]) {
                    window.location.href = urlMatch[0];
                    return 'url_match';
                }

                if (candidates.length === 0) return 'failed';

                // 3. 알림 title 매칭 (전체 일치 → 구분자 분리 토큰 일치 순)
                if (cleanTitle && cleanTitle !== 'Google Chat') {
                    const lowerTitle = cleanTitle.toLowerCase();
                    for (const el of candidates) {
                        const label = (el.getAttribute('aria-label') || '').toLowerCase();
                        const text = (el.innerText || '').toLowerCase();
                        if (label.includes(lowerTitle) || text.split('\\n').some(line => line.trim().toLowerCase() === lowerTitle)) {
                            el.click();
                            return 'title_match';
                        }
                    }
                    const variants = Array.from(new Set(
                        [cleanTitle].concat(cleanTitle.split(/\\s*[-:|,()]\\s*/))
                            .map(v => v.trim().toLowerCase())
                            .filter(v => v.length >= 2 && v !== 'google chat')
                    )).sort((a, b) => b.length - a.length);

                    for (const variant of variants) {
                        for (const el of candidates) {
                            const label = (el.getAttribute('aria-label') || '').toLowerCase();
                            const text = (el.innerText || '').toLowerCase();
                            if (label.includes(variant) || text.includes(variant)) {
                                el.click();
                                return 'title_match';
                            }
                        }
                    }
                }
                return 'failed';
            }

            function handleNotifClickInCurrentFrame(notifId, title, tag, dataStr) {
                let handled = false;
                if (notifId && window.__gcNotifMap && window.__gcNotifMap[notifId]) {
                    const instance = window.__gcNotifMap[notifId];
                    try {
                        handled = instance._emit('click');
                    } catch (e) {}
                }
                if (handled) return 'onclick';
                return tryNavigateToChatRoom(title, tag, dataStr);
            }

            window.addEventListener('message', function(event) {
                const data = event && event.data;
                if (data && data.__gcNotifClick === true) {
                    handleNotifClickInCurrentFrame(data.notifId || '', data.title || '', data.tag || '', data.data || '');
                }
            });

            window.__triggerGoogleChatNotificationClick = function(notifId, title, tag, dataStr) {
                const result = handleNotifClickInCurrentFrame(notifId, title, tag, dataStr);
                let frameCount = 0;
                try {
                    const frames = document.querySelectorAll('iframe');
                    frameCount = frames.length;
                    for (const frame of frames) {
                        if (frame.contentWindow) {
                            frame.contentWindow.postMessage({
                                __gcNotifClick: true,
                                notifId: notifId || '',
                                title: title || '',
                                tag: tag || '',
                                data: dataStr || ''
                            }, '*');
                        }
                    }
                } catch (e) {}
                if (result === 'failed' && frameCount > 0) {
                    return 'iframe_dispatched';
                }
                return result;
            };

            if (typeof Navigator !== 'undefined' && Navigator.prototype) {
                Navigator.prototype.setAppBadge = function(contents) {
                    const count = typeof contents === 'number' && isFinite(contents) ? Math.max(0, Math.floor(contents)) : 1;
                    try {
                        window.webkit.messageHandlers.\(Self.badgeHandlerName).postMessage({ badgeCount: count });
                    } catch (e) {}
                    return Promise.resolve();
                };
                Navigator.prototype.clearAppBadge = function() {
                    try {
                        window.webkit.messageHandlers.\(Self.badgeHandlerName).postMessage({ badgeCount: 0 });
                    } catch (e) {}
                    return Promise.resolve();
                };
            }

            if (window === window.top) {
                let lastTitle = '';
                function reportTitle() {
                    const current = document.title || '';
                    if (current !== lastTitle) {
                        lastTitle = current;
                        try {
                            window.webkit.messageHandlers.\(Self.badgeHandlerName).postMessage({
                                title: current
                            });
                        } catch (e) {}
                    }
                }

                const observer = new MutationObserver(reportTitle);
                function attachTitleObserver() {
                    const titleEl = document.querySelector('title');
                    if (titleEl) {
                        observer.observe(titleEl, { childList: true, subtree: true, characterData: true });
                        reportTitle();
                    } else {
                        setTimeout(attachTitleObserver, 500);
                    }
                }

                if (document.readyState === 'loading') {
                    document.addEventListener('DOMContentLoaded', attachTitleObserver);
                } else {
                    attachTitleObserver();
                }
                setInterval(reportTitle, 2000);
            }
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false)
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

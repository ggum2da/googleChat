import AppKit
import Foundation
import UserNotifications
import WebKit

/// 웹페이지의 `Notification` API와 읽지 않은 메시지 수(`document.title`)를 macOS 알림 센터 및 Dock 배지로 연결하는 브릿지
@MainActor
final class NotificationBridge: NSObject, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    static let shared = NotificationBridge()

    static let notificationHandlerName = "googleChatNotification"
    static let badgeHandlerName = "googleChatBadge"

    private override init() {
        super.init()
    }

    /// macOS 로컬 알림 권한을 요청하고 알림 델리게이트를 등록함
    func configureNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// 메인 프레임에 주입되어 웹 `Notification` 호출과 `<title>` 변경을 감지하는 자바스크립트
    var userScript: WKUserScript {
        let source = """
        (function() {
            if (window.__googleChatBridgeInstalled) return;
            window.__googleChatBridgeInstalled = true;

            class NativeNotification {
                static permission = 'granted';
                static requestPermission(callback) {
                    if (typeof callback === 'function') {
                        callback('granted');
                    }
                    return Promise.resolve('granted');
                }
                constructor(title, options = {}) {
                    this.title = title || 'Google Chat';
                    this.body = options.body || '';
                    this.tag = options.tag || '';
                    try {
                        window.webkit.messageHandlers.\(Self.notificationHandlerName).postMessage({
                            title: String(this.title),
                            body: String(this.body),
                            tag: String(this.tag)
                        });
                    } catch (e) {}
                }
                close() {}
                addEventListener() {}
                removeEventListener() {}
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
        })();
        """
        return WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true)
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
            let title = (payload["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = (payload["body"] as? String) ?? ""
            let tag = (payload["tag"] as? String) ?? ""
            postLocalNotification(
                title: (title?.isEmpty == false ? title! : "Google Chat"),
                body: body,
                identifier: tag.isEmpty ? UUID().uuidString : tag
            )
        } else if name == Self.badgeHandlerName {
            let title = (payload["title"] as? String) ?? ""
            updateDockBadge(from: title)
        }
    }

    private func postLocalNotification(title: String, body: String, identifier: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// 페이지 타이틀의 `(N)` 패턴을 파싱해 Dock 아이콘 배지 숫자를 갱신함
    private func updateDockBadge(from title: String) {
        // Google Chat titles typically look like "(3) Google Chat" or "(12) ..."
        let pattern = #"^\((\d+\+?)\)"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
           let range = Range(match.range(at: 1), in: title) {
            NSApp.dockTile.badgeLabel = String(title[range])
        } else {
            NSApp.dockTile.badgeLabel = nil
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor in
            if NSApp.isActive {
                completionHandler([])
            } else {
                completionHandler([.banner, .sound, .badge])
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                window.makeKeyAndOrderFront(nil)
            }
            completionHandler()
        }
    }
}

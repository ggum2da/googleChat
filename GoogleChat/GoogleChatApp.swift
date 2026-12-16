import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the Dock so notifications and unread badges continue to work
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
}

@main
struct GoogleChatApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var webViewController = WebViewController()
    @StateObject private var themeManager = ThemeManager()
    @StateObject private var weatherService = WeatherService()
    @StateObject private var updaterService = UpdaterService()

    var body: some Scene {
        WindowGroup {
            ContentView(
                webViewController: webViewController,
                themeManager: themeManager,
                weatherService: weatherService
            )
            .frame(minWidth: 760, minHeight: 560)
        }
        .defaultSize(width: 1120, height: 780)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Google Chat") {
                    let paragraphStyle = NSMutableParagraphStyle()
                    paragraphStyle.alignment = .center
                    paragraphStyle.lineSpacing = 3

                    let creditsText = """
                    이 앱은 Google Chat을 보다 사용하기 편하게 만들기 위해서 만들어졌습니다.
                    그 어떠한 수입구조 없이 무료 배포하고 있으니 많이 사용해주시길 바랍니다.

                    - CircleNine's. 올림 -
                    """

                    let credits = NSAttributedString(
                        string: creditsText,
                        attributes: [
                            .font: NSFont.systemFont(ofSize: 11),
                            .foregroundColor: NSColor.secondaryLabelColor,
                            .paragraphStyle: paragraphStyle
                        ]
                    )

                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Google Chat",
                        .credits: credits
                    ])
                }
            }

            CommandGroup(after: .appInfo) {
                Button("최신버전 확인...") {
                    updaterService.checkForUpdates(userInitiated: true)
                }
            }

            CommandMenu("탐색") {
                Button("새로고침") {
                    webViewController.reload()
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Google Chat 홈") {
                    webViewController.loadHome()
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])

                Button("Google 캘린더") {
                    webViewController.loadCalendar()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Divider()

                Button("뒤로") {
                    webViewController.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!webViewController.canGoBack)

                Button("앞으로") {
                    webViewController.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!webViewController.canGoForward)

                Divider()

                Button("기본 브라우저에서 열기") {
                    webViewController.openCurrentInBrowser()
                }

                Divider()

                Button("로그아웃 (계정 전환)") {
                    webViewController.signOut()
                }
            }

            CommandGroup(after: .toolbar) {
                Button("확대") {
                    webViewController.zoomIn()
                }
                .keyboardShortcut("=", modifiers: .command)

                Button("축소") {
                    webViewController.zoomOut()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("원래 크기") {
                    webViewController.resetZoom()
                }
                .keyboardShortcut("0", modifiers: .command)
            }
        }

        Settings {
            SettingsView(themeManager: themeManager, weatherService: weatherService)
        }
    }
}

import AppKit
import FirebaseAnalytics
import FirebaseCore
import SwiftUI

extension Notification.Name {
    /// 창이 닫힌 상태에서 Dock 클릭 등으로 다시 열릴 때(Warm Start) 전달되는 알림
    static let googleChatWarmStart = Notification.Name("googleChatWarmStart")
}

/// macOS 앱 생명주기(Firebase 초기화, 창 닫기 시 백그라운드 유지, Dock 클릭 시 창 복원)를 관리하는 델리게이트
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 메인 채팅 창 참조 (`⌘W` 단축키를 숨김으로 전환할 때 다른 창과 구분하기 위해 사용)
    static weak var mainChatWindow: NSWindow?
    private var closeShortcutMonitor: Any?

    /// 앱 시작 시 `GoogleService-Info.plist`를 기반으로 Firebase Analytics를 초기화하고 메인 창 `⌘W`를 숨김(`⌘H`)으로 연결함
    func applicationDidFinishLaunching(_ notification: Notification) {
        if FirebaseApp.app() == nil,
           Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        }

        closeShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command,
               event.charactersIgnoringModifiers?.lowercased() == "w",
               let mainWindow = Self.mainChatWindow,
               NSApp.keyWindow === mainWindow {
                NSApp.hide(nil)
                return nil
            }
            return event
        }
    }

    /// 마지막 창이 닫혀도 앱을 종료하지 않고 Dock에 유지하여 알림/배지를 계속 수신함
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    /// Dock 아이콘 클릭 시 숨겨지거나 닫혀 있던 메인 창을 다시 화면 앞으로 복원함
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        sender.unhide(nil)
        if !flag {
            for window in sender.windows where window.canBecomeMain {
                if window.isMiniaturized {
                    window.deminiaturize(nil)
                }
                window.makeKeyAndOrderFront(nil)
            }
            NotificationCenter.default.post(name: .googleChatWarmStart, object: nil)
        }
        sender.activate(ignoringOtherApps: true)
        return true
    }
}

/// 앱의 진입점 및 전역 상태(웹뷰, 테마, 날씨, 업데이터)와 메뉴바 단축키/설정 씬을 구성
@main
struct GoogleChatApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Google Chat 웹뷰 탐색 및 로그인 세션을 제어하는 컨트롤러
    @StateObject private var webViewController = WebViewController()
    /// 앱 테마 색상과 라이트/다크 화면 모드를 관리하는 객체
    @StateObject private var themeManager = ThemeManager()
    /// 현재 위치 기반 날씨 및 시간대 효과를 제공하는 서비스
    @StateObject private var weatherService = WeatherService()
    /// GitHub Releases 기반 인앱 업데이트 확인 및 설치를 담당하는 서비스
    @StateObject private var updaterService = UpdaterService()

    var body: some Scene {
        WindowGroup {
            ContentView(
                webViewController: webViewController,
                themeManager: themeManager,
                weatherService: weatherService,
                updaterService: updaterService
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

                Button("회의실 예약") {
                    webViewController.loadMeetingRoom()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])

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

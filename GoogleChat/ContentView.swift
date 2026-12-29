import SwiftUI

/// 메인 창 UI: Google Chat 웹뷰, 상단 날씨 네비게이션 바, 로그인 상태 배지 및 툴바를 구성
struct ContentView: View {
    /// 웹뷰 상태 및 탐색/로그인 제어 컨트롤러
    @ObservedObject var webViewController: WebViewController
    /// 테마 색상 및 화면 모드 관리자
    @ObservedObject var themeManager: ThemeManager
    /// 실시간 날씨 및 시간대 상태 서비스
    @ObservedObject var weatherService: WeatherService
    /// 앱 진입 및 백그라운드 복귀 시 업데이트 상태를 관리하는 서비스
    @ObservedObject var updaterService: UpdaterService
    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if webViewController.authState == .needsLogin {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.exclamationmark")
                            .foregroundStyle(themeManager.themeColor.color)
                        Text("Google 로그인 세션이 없습니다. 로그인을 완료하면 Google Chat에 자동 적용됩니다.")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(themeManager.themeColor.color.opacity(0.10))
                }

                ChatWebView(controller: webViewController)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if webViewController.authState == .checking {
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Google 로그인 세션 확인 중...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            GeometryReader { geo in
                Group {
                    if weatherService.isWeatherInfoEnabled && weatherService.isEnabled {
                        WeatherNavBarBackground(
                            condition: weatherService.activeCondition,
                            period: weatherService.activePeriod
                        )
                    } else {
                        // 날씨 효과 비활성화 시 기본 네비게이션 바 배경색
                        (colorScheme == .dark
                            ? Color(red: 0x38 / 255.0, green: 0x40 / 255.0, blue: 0x4A / 255.0)
                            : Color(red: 0xE8 / 255.0, green: 0xED / 255.0, blue: 0xF5 / 255.0))
                    }
                }
                .frame(width: geo.size.width, height: max(geo.safeAreaInsets.top, 52))
                .ignoresSafeArea(.container, edges: .top)
            }
            .allowsHitTesting(false)

            if webViewController.isLoading {
                ProgressView(value: webViewController.estimatedProgress, total: 1.0)
                    .progressViewStyle(.linear)
                    .tint(themeManager.themeColor.color)
                    .frame(height: 2)
            } else {
                Rectangle()
                    .fill(themeManager.themeColor.color.opacity(0.85))
                    .frame(height: 2)
            }
        }
        .background(WindowTitlebarConfigurator(transparentTitlebar: true))
        .tint(themeManager.themeColor.color)
        .navigationTitle(webViewController.pageTitle)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    webViewController.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!webViewController.canGoBack)
                .help("뒤로 (⌘[)")

                Button {
                    webViewController.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!webViewController.canGoForward)
                .help("앞으로 (⌘])")

                Button {
                    webViewController.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("새로고침 (⌘R)")

                if updaterService.hasAvailableUpdate {
                    Button {
                        updaterService.showUpdateWindow()
                    } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                    .help("새 버전 v\(updaterService.availableVersion ?? "") 업데이트 가능 (클릭하여 설치)")
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if weatherService.isWeatherInfoEnabled {
                    Button {
                        weatherService.refreshNow(forceLocationUpdate: true)
                    } label: {
                        HStack(spacing: 4) {
                            if weatherService.isFetching {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: weatherService.activeCondition.symbolName(for: weatherService.activePeriod))
                            }
                            if let temp = weatherService.temperatureCelsius {
                                Text("\(Int(round(temp)))°")
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                    }
                    .help(weatherTooltip)
                }

                Button {
                    webViewController.loadHome()
                } label: {
                    Image(systemName: "bubble.left.and.bubble.right")
                }
                .help("Google Chat 홈 (⇧⌘H)")

                Button {
                    webViewController.loadCalendar()
                } label: {
                    Image(systemName: "calendar")
                }
                .help("Google 캘린더 열기 (⇧⌘C)")

                Button {
                    webViewController.loadMeetingRoom()
                } label: {
                    Image(systemName: "clock")
                }
                .help("회의실 예약 (⇧⌘M)")

                Button {
                    webViewController.openCurrentInBrowser()
                } label: {
                    Image(systemName: "safari")
                }
                .help("기본 브라우저에서 열기")

                Button {
                    openSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("설정 (⌘,)")
            }
        }
        .onAppear {
            themeManager.applyAppearance()
            themeManager.applyAppIcon()
            webViewController.applyAppearance(themeManager.appearance)
            webViewController.applyChatFontScale(themeManager.chatFontScale)
            weatherService.startIfNeeded()
            NotificationBridge.shared.configureNotifications()
            webViewController.loadInitialIfNeeded()
            updaterService.checkForUpdatesSilently()
        }
        .onReceive(NotificationCenter.default.publisher(for: .googleChatWarmStart)) { _ in
            updaterService.checkForUpdatesSilently()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            updaterService.handleDidEnterBackground()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            updaterService.handleDidBecomeForeground()
        }
        .onChange(of: themeManager.selectedAppearanceRaw) { _, _ in
            webViewController.applyAppearance(themeManager.appearance)
        }
        .onChange(of: themeManager.chatFontScale) { _, newScale in
            webViewController.applyChatFontScale(newScale)
        }
        .onChange(of: colorScheme) { _, _ in
            webViewController.applyAppearance(themeManager.appearance)
        }
    }

    /// 툴바 날씨 아이콘에 마우스를 올렸을 때 표시할 상세 위치·시간대·날씨 안내 문구
    private var weatherTooltip: String {
        let loc = weatherService.locationName ?? "현재 위치"
        let period = weatherService.activePeriod.displayName
        let cond = weatherService.activeCondition.displayName
        if let temp = weatherService.temperatureCelsius {
            return "\(loc) · \(period) · \(cond) \(Int(round(temp)))°C (클릭하여 새로고침)"
        }
        return "\(loc) · \(period) · \(cond) (클릭하여 새로고침)"
    }
}

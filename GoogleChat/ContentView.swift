import SwiftUI

struct ContentView: View {
    @ObservedObject var webViewController: WebViewController
    @ObservedObject var themeManager: ThemeManager
    @ObservedObject var weatherService: WeatherService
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

            if weatherService.isEnabled {
                GeometryReader { geo in
                    WeatherNavBarBackground(
                        condition: weatherService.activeCondition,
                        period: weatherService.activePeriod
                    )
                    .frame(width: geo.size.width, height: max(geo.safeAreaInsets.top, 52))
                    .ignoresSafeArea(.container, edges: .top)
                }
                .allowsHitTesting(false)
            }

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
        .background(WindowTitlebarConfigurator(transparentTitlebar: weatherService.isEnabled))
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
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if weatherService.isEnabled {
                    Button {
                        weatherService.refreshNow()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: weatherService.activeCondition.symbolName(for: weatherService.activePeriod))
                            if let temp = weatherService.temperatureCelsius {
                                Text("\(Int(round(temp)))°")
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                    }
                    .help(weatherTooltip)
                }

                Button {
                    webViewController.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("새로고침 (⌘R)")

                Button {
                    webViewController.loadHome()
                } label: {
                    Image(systemName: "house")
                }
                .help("Google Chat 홈 (⇧⌘H)")

                Button {
                    webViewController.loadCalendar()
                } label: {
                    Image(systemName: "calendar")
                }
                .help("Google 캘린더 열기 (⇧⌘C)")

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
            webViewController.applyAppearance(themeManager.appearance)
            weatherService.startIfNeeded()
            NotificationBridge.shared.configureNotifications()
            webViewController.loadInitialIfNeeded()
        }
        .onChange(of: themeManager.selectedAppearanceRaw) { _, _ in
            webViewController.applyAppearance(themeManager.appearance)
        }
        .onChange(of: colorScheme) { _, _ in
            webViewController.applyAppearance(themeManager.appearance)
        }
    }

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

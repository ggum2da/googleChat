import CoreLocation
import SwiftUI

/// 설정 창(`⌘,`): 테마 색상, 화면 모드, 날씨 효과 ON/OFF 및 미리보기 옵션을 제공
struct SettingsView: View {
    @ObservedObject var themeManager: ThemeManager
    @ObservedObject var weatherService: WeatherService
    @ObservedObject private var notificationBridge = NotificationBridge.shared
    @ObservedObject private var orgChartBridge = OrgChartBridge.shared

    private let columns = [
        GridItem(.adaptive(minimum: 120), spacing: 10)
    ]

    private let iconColumns = Array(
        repeating: GridItem(.flexible(), spacing: 10),
        count: 4
    )

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: iconColumns, spacing: 10) {
                    ForEach(AppIconOption.allCases) { option in
                        Button {
                            themeManager.appIcon = option
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    if let nsImage = themeManager.iconImage(for: option) {
                                        Image(nsImage: nsImage)
                                            .resizable()
                                            .interpolation(.high)
                                            .aspectRatio(contentMode: .fit)
                                            .frame(width: 56, height: 56)
                                    } else {
                                        RoundedRectangle(cornerRadius: 12)
                                            .fill(Color.secondary.opacity(0.2))
                                            .frame(width: 56, height: 56)
                                    }

                                    if themeManager.appIcon == option {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundStyle(.white, themeManager.themeColor.color)
                                            .offset(x: 4, y: -4)
                                    }
                                }

                                Text(option.displayName)
                                    .font(.system(size: 12, weight: themeManager.appIcon == option ? .semibold : .regular))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(themeManager.appIcon == option
                                          ? themeManager.themeColor.color.opacity(0.14)
                                          : Color.secondary.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(
                                        themeManager.appIcon == option ? themeManager.themeColor.color : Color.clear,
                                        lineWidth: 1.5
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("앱 아이콘")
            }

            Section {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                    ForEach(AppThemeColor.allCases) { preset in
                        Button {
                            themeManager.themeColor = preset
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(preset.color)
                                    .frame(width: 16, height: 16)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                                    )

                                Text(preset.displayName)
                                    .font(.system(size: 12))
                                    .lineLimit(1)

                                Spacer(minLength: 0)

                                if themeManager.themeColor == preset {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(preset.color)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(themeManager.themeColor == preset
                                          ? preset.color.opacity(0.14)
                                          : Color.secondary.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(
                                        themeManager.themeColor == preset ? preset.color : Color.clear,
                                        lineWidth: 1.5
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("테마 색상")
            }

            Section {
                Picker("", selection: $themeManager.selectedAppearanceRaw) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                .frame(maxWidth: .infinity)
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text("화면 모드")
            }

            Section {
                HStack {
                    Text("글자 크기")
                    Spacer()
                    Text("\(Int(round(themeManager.chatFontScale * 100)))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button("기본값") {
                        themeManager.chatFontScale = 1.0
                    }
                    .controlSize(.small)
                    .disabled(abs(themeManager.chatFontScale - 1.0) < 0.001)
                }

                HStack(spacing: 10) {
                    Button {
                        themeManager.chatFontScale = max(0.8, (themeManager.chatFontScale * 20 - 1).rounded() / 20)
                    } label: {
                        Image(systemName: "textformat.size.smaller")
                    }
                    .buttonStyle(.borderless)
                    .disabled(themeManager.chatFontScale <= 0.801)
                    .help("글자 작게")

                    Slider(value: $themeManager.chatFontScale, in: 0.8...1.5, step: 0.05)

                    Button {
                        themeManager.chatFontScale = min(1.5, (themeManager.chatFontScale * 20 + 1).rounded() / 20)
                    } label: {
                        Image(systemName: "textformat.size.larger")
                    }
                    .buttonStyle(.borderless)
                    .disabled(themeManager.chatFontScale >= 1.499)
                    .help("글자 크게")
                }

                Text("채팅방 메시지 영역의 글자 크기를 조절합니다. 변경 즉시 적용되며 앱을 다시 실행해도 유지됩니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text("채팅 글자 크기")
            }

            Section {
                Toggle("날씨 정보 사용", isOn: $weatherService.isWeatherInfoEnabled)

                if weatherService.isWeatherInfoEnabled {
                    Toggle("네비게이션 바 날씨 효과", isOn: $weatherService.isEnabled)

                    HStack {
                        Text("현재 위치 날씨")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(weatherStatusText)
                            .foregroundStyle(.primary)
                    }
                    .font(.system(size: 12))

                    Picker("날씨 미리보기", selection: $weatherService.previewConditionRaw) {
                        Text("자동 (현재 위치)").tag("auto")
                        ForEach(WeatherCondition.allCases) { condition in
                            Text(condition.displayName).tag(condition.rawValue)
                        }
                    }

                    Picker("시간대 미리보기", selection: $weatherService.previewPeriodRaw) {
                        Text("자동 (현재 시간)").tag("auto")
                        ForEach(DayPeriod.allCases) { period in
                            Text(period.displayName).tag(period.rawValue)
                        }
                    }

                    if weatherService.authorizationStatus == .denied || weatherService.authorizationStatus == .restricted {
                        Text("위치 서비스 권한이 꺼져 있어 유선 랜/IP 기반 지역 날씨를 사용합니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("날씨 정보 사용이 꺼져 있어 위치 조회 및 날씨 효과를 표시하지 않습니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("날씨 효과")
            }

            Section {
                Toggle("푸시 알림 사용", isOn: $notificationBridge.isNotificationsEnabled)

                if notificationBridge.isNotificationsEnabled {
                    Toggle("푸시 메시지 내용 표시", isOn: $notificationBridge.showMessagePreview)
                    Text(notificationBridge.showMessagePreview
                         ? "알림 배너에 실제 메시지 본문을 표시합니다."
                         : "알림 배너에서 메시지 본문을 가리고 '새 메시지가 도착했습니다.'로 표시합니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        Text("macOS 알림 상태")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(notificationBridge.lastStatusMessage)
                            .font(.system(size: 12))
                    }

                    HStack {
                        Button("테스트 알림 보내기") {
                            notificationBridge.sendTestNotification()
                        }
                        Spacer()
                        Button("상태 새로고침") {
                            Task {
                                await notificationBridge.refreshNotificationStatus()
                            }
                        }
                    }
                } else {
                    Text("푸시 알림이 꺼져 있어 새 메시지 배너를 표시하지 않습니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("알림")
            }

            if orgChartBridge.isAllowedUserDomain {
                Section {
                    Toggle("사이드바 조직도 표시", isOn: $orgChartBridge.isSidebarEnabled)
                    Toggle("새 채팅 조직도 패널 표시", isOn: $orgChartBridge.isPanelEnabled)
                } header: {
                    Text("조직도")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 780)
        .tint(themeManager.themeColor.color)
        .task {
            await notificationBridge.refreshNotificationStatus()
        }
    }

    /// 설정 창에 표시할 현재 위치·시간대·날씨·기온 요약 문자열
    private var weatherStatusText: String {
        let location = weatherService.locationName ?? "위치 확인 중"
        let period = weatherService.livePeriod.displayName
        let condition = weatherService.liveCondition.displayName
        if let temp = weatherService.temperatureCelsius {
            return "\(location) · \(period) · \(condition) \(Int(round(temp)))°C"
        }
        return "\(location) · \(period) · \(condition)"
    }
}

import CoreLocation
import SwiftUI

/// 설정 창(`⌘,`): 테마 색상, 화면 모드, 날씨 효과 ON/OFF 및 미리보기 옵션을 제공
struct SettingsView: View {
    @ObservedObject var themeManager: ThemeManager
    @ObservedObject var weatherService: WeatherService

    private let columns = [
        GridItem(.adaptive(minimum: 120), spacing: 10)
    ]

    var body: some View {
        Form {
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
                Picker("화면 모드", selection: $themeManager.selectedAppearanceRaw) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("화면 모드")
            }

            Section {
                Toggle("네비게이션 바 날씨 효과", isOn: $weatherService.isEnabled)

                if weatherService.isEnabled {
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
                        Text("위치 권한이 꺼져 있어 기본 날씨로 표시됩니다. 시스템 설정 > 개인정보 보호 및 보안 > 위치 서비스에서 GoogleChat을 허용해 주세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("날씨 효과")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 500)
        .tint(themeManager.themeColor.color)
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

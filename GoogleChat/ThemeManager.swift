import AppKit
import SwiftUI

/// 네이티브 앱 UI에 적용할 테마 강조 색상 프리셋
enum AppThemeColor: String, CaseIterable, Identifiable {
    case green
    case blue
    case teal
    case purple
    case orange
    case pink
    case system

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .green: return "Google Chat 그린"
        case .blue: return "코발트 블루"
        case .teal: return "틸 그린"
        case .purple: return "바이올렛"
        case .orange: return "선셋 오렌지"
        case .pink: return "로즈 핑크"
        case .system: return "macOS 시스템 색상"
        }
    }

    var color: Color {
        switch self {
        case .green: return Color(red: 0.0, green: 0.67, blue: 0.28)
        case .blue: return Color(red: 0.10, green: 0.45, blue: 0.91)
        case .teal: return Color(red: 0.0, green: 0.54, blue: 0.48)
        case .purple: return Color(red: 0.56, green: 0.14, blue: 0.67)
        case .orange: return Color(red: 0.96, green: 0.32, blue: 0.12)
        case .pink: return Color(red: 0.85, green: 0.11, blue: 0.38)
        case .system: return .accentColor
        }
    }
}

/// 앱 및 웹뷰의 화면 모드(시스템/라이트/다크) 설정
enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "시스템 설정 따르기"
        case .light: return "라이트 모드"
        case .dark: return "다크 모드"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// 테마 색상과 화면 모드를 `@AppStorage`에 영구 저장하고 앱 전체에 반영하는 관리자
@MainActor
final class ThemeManager: ObservableObject {
    /// 사용자가 선택한 테마 색상 rawValue
    @AppStorage("selectedThemeColor") var selectedThemeColorRaw: String = AppThemeColor.green.rawValue {
        didSet {
            objectWillChange.send()
            AnalyticsService.logThemeChange(type: "color", value: selectedThemeColorRaw)
        }
    }

    /// 사용자가 선택한 화면 모드 rawValue
    @AppStorage("selectedAppearance") var selectedAppearanceRaw: String = AppAppearance.system.rawValue {
        didSet {
            objectWillChange.send()
            applyAppearance()
            AnalyticsService.logThemeChange(type: "appearance", value: selectedAppearanceRaw)
        }
    }

    /// 현재 적용 중인 테마 색상
    var themeColor: AppThemeColor {
        get { AppThemeColor(rawValue: selectedThemeColorRaw) ?? .green }
        set { selectedThemeColorRaw = newValue.rawValue }
    }

    /// 현재 적용 중인 화면 모드
    var appearance: AppAppearance {
        get { AppAppearance(rawValue: selectedAppearanceRaw) ?? .system }
        set { selectedAppearanceRaw = newValue.rawValue }
    }

    /// 선택된 화면 모드를 `NSApp.appearance`에 즉시 반영함
    func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }
}

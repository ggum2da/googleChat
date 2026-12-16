import AppKit
import SwiftUI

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

@MainActor
final class ThemeManager: ObservableObject {
    @AppStorage("selectedThemeColor") var selectedThemeColorRaw: String = AppThemeColor.green.rawValue {
        didSet { objectWillChange.send() }
    }

    @AppStorage("selectedAppearance") var selectedAppearanceRaw: String = AppAppearance.system.rawValue {
        didSet {
            objectWillChange.send()
            applyAppearance()
        }
    }

    var themeColor: AppThemeColor {
        get { AppThemeColor(rawValue: selectedThemeColorRaw) ?? .green }
        set { selectedThemeColorRaw = newValue.rawValue }
    }

    var appearance: AppAppearance {
        get { AppAppearance(rawValue: selectedAppearanceRaw) ?? .system }
        set { selectedAppearanceRaw = newValue.rawValue }
    }

    func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }
}

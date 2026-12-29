import AppKit
import SwiftUI

/// 네이티브 앱 UI에 적용할 테마 강조 색상 프리셋
enum AppThemeColor: String, CaseIterable, Identifiable {
    case green
    case orange
    case pink
    case purple
    case blue

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .green: return "기본"
        case .orange: return "선셋 오렌지"
        case .pink: return "로즈 핑크"
        case .purple: return "바이올렛"
        case .blue: return "코발트 블루"
        }
    }

    var color: Color {
        switch self {
        case .green: return Color(red: 0.0, green: 0.67, blue: 0.28)
        case .orange: return Color(red: 0.96, green: 0.32, blue: 0.12)
        case .pink: return Color(red: 0.85, green: 0.11, blue: 0.38)
        case .purple: return Color(red: 0.56, green: 0.14, blue: 0.67)
        case .blue: return Color(red: 0.10, green: 0.45, blue: 0.91)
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

/// 설정에서 선택할 수 있는 앱 아이콘 프리셋
enum AppIconOption: String, CaseIterable, Identifiable {
    case `default` = "AppIcon"
    case orange = "AppIcon_Orange"
    case pink = "AppIcon_Pink"
    case purple = "AppIcon_Purple"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .default: return "기본"
        case .orange: return "오렌지"
        case .pink: return "핑크"
        case .purple: return "퍼플"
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

    /// 사용자가 선택한 앱 아이콘 rawValue
    @AppStorage("selectedAppIcon") var selectedAppIconRaw: String = AppIconOption.default.rawValue {
        didSet {
            objectWillChange.send()
            applyAppIcon()
        }
    }

    /// 사용자가 선택한 채팅 영역 글자 크기 배율 (기본값 1.0, 범위 0.8 ~ 1.5)
    @AppStorage("chatFontScale") var chatFontScale: Double = 1.0 {
        didSet {
            objectWillChange.send()
        }
    }

    init() {
        applyAppIcon()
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

    /// 현재 선택된 앱 아이콘
    var appIcon: AppIconOption {
        get { AppIconOption(rawValue: selectedAppIconRaw) ?? .default }
        set { selectedAppIconRaw = newValue.rawValue }
    }

    /// 에셋 또는 `.icns` 리소스에서 해당 앱 아이콘 이미지를 불러옴
    func iconImage(for option: AppIconOption) -> NSImage? {
        let rawImage: NSImage?
        if let icnsURL = Bundle.main.url(forResource: option.rawValue, withExtension: "icns"),
           let image = NSImage(contentsOf: icnsURL) {
            rawImage = image
        } else {
            rawImage = NSImage(named: option.rawValue)
        }
        guard let rawImage else { return nil }
        return roundedDockIcon(from: rawImage)
    }

    /// 전체 사각형 아이콘 이미지에 macOS Dock 표준 여백과 둥근 모서리(Squircle 비율)를 적용함
    private func roundedDockIcon(from source: NSImage) -> NSImage {
        let canvasSize = NSSize(width: 512, height: 512)
        let inset = canvasSize.width * 0.095
        let iconRect = NSRect(
            x: inset,
            y: inset,
            width: canvasSize.width - inset * 2,
            height: canvasSize.height - inset * 2
        )
        let cornerRadius = iconRect.width * 0.225

        let result = NSImage(size: canvasSize)
        result.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        let clipPath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)
        clipPath.addClip()
        source.draw(in: iconRect, from: NSRect(origin: .zero, size: source.size), operation: .sourceOver, fraction: 1.0)
        result.unlockFocus()
        return result
    }

    /// 선택된 앱 아이콘을 Dock 및 앱 번들 커스텀 아이콘(`NSWorkspace.setIcon`)에 반영해 종료 후에도 유지함
    func applyAppIcon() {
        let bundlePath = Bundle.main.bundlePath
        if appIcon == .default {
            NSApp?.applicationIconImage = nil
            NSWorkspace.shared.setIcon(nil, forFile: bundlePath, options: [])
        } else if let image = iconImage(for: appIcon) {
            NSApp?.applicationIconImage = image
            NSWorkspace.shared.setIcon(image, forFile: bundlePath, options: [])
        }
        NSApp?.dockTile.display()
    }

    /// 선택된 화면 모드를 `NSApp.appearance`에 즉시 반영함
    func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }
}

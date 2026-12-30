import AppKit
import SwiftUI

/// 상단 네비게이션 바(툴바) 영역에 날씨와 시간대(낮/오후/밤)에 맞는 그라데이션 및 애니메이션 효과를 그리는 뷰
struct WeatherNavBarBackground: View {
    let condition: WeatherCondition
    let period: DayPeriod
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                gradientBackground
                Canvas { context, size in
                    drawEffect(context: &context, size: size, time: time)
                }
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }

    private var isDarkTheme: Bool {
        colorScheme == .dark
    }

    private var gradientBackground: some View {
        let colors = gradientColors(for: condition, period: period, isDarkTheme: isDarkTheme)
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    private func gradientColors(
        for condition: WeatherCondition,
        period: DayPeriod,
        isDarkTheme: Bool
    ) -> [Color] {
        switch (condition, period) {
        // 맑음
        case (.clear, .day):
            return isDarkTheme
                ? [Color(red: 0.14, green: 0.25, blue: 0.38), Color(red: 0.28, green: 0.26, blue: 0.16)]
                : [Color(red: 0.78, green: 0.90, blue: 0.99), Color(red: 0.99, green: 0.93, blue: 0.78)]
        case (.clear, .afternoon):
            return isDarkTheme
                ? [Color(red: 0.26, green: 0.17, blue: 0.29), Color(red: 0.38, green: 0.22, blue: 0.16)]
                : [Color(red: 0.97, green: 0.80, blue: 0.67), Color(red: 0.93, green: 0.72, blue: 0.78)]
        case (.clear, .night):
            return isDarkTheme
                ? [Color(red: 0.07, green: 0.09, blue: 0.20), Color(red: 0.13, green: 0.11, blue: 0.27)]
                : [Color(red: 0.16, green: 0.21, blue: 0.38), Color(red: 0.25, green: 0.22, blue: 0.44)]

        // 흐림 / 안개
        case (.cloudy, .day), (.fog, .day):
            return isDarkTheme
                ? [Color(red: 0.16, green: 0.19, blue: 0.23), Color(red: 0.22, green: 0.25, blue: 0.29)]
                : [Color(red: 0.84, green: 0.88, blue: 0.93), Color(red: 0.91, green: 0.93, blue: 0.96)]
        case (.cloudy, .afternoon), (.fog, .afternoon):
            return isDarkTheme
                ? [Color(red: 0.22, green: 0.18, blue: 0.22), Color(red: 0.29, green: 0.22, blue: 0.21)]
                : [Color(red: 0.86, green: 0.79, blue: 0.80), Color(red: 0.92, green: 0.83, blue: 0.78)]
        case (.cloudy, .night), (.fog, .night):
            return isDarkTheme
                ? [Color(red: 0.10, green: 0.12, blue: 0.17), Color(red: 0.14, green: 0.16, blue: 0.22)]
                : [Color(red: 0.22, green: 0.25, blue: 0.33), Color(red: 0.28, green: 0.30, blue: 0.38)]

        // 비
        case (.rain, .day):
            return isDarkTheme
                ? [Color(red: 0.11, green: 0.18, blue: 0.27), Color(red: 0.15, green: 0.23, blue: 0.32)]
                : [Color(red: 0.71, green: 0.82, blue: 0.92), Color(red: 0.79, green: 0.87, blue: 0.94)]
        case (.rain, .afternoon):
            return isDarkTheme
                ? [Color(red: 0.16, green: 0.16, blue: 0.26), Color(red: 0.24, green: 0.19, blue: 0.26)]
                : [Color(red: 0.70, green: 0.74, blue: 0.85), Color(red: 0.81, green: 0.75, blue: 0.82)]
        case (.rain, .night):
            return isDarkTheme
                ? [Color(red: 0.07, green: 0.11, blue: 0.20), Color(red: 0.10, green: 0.15, blue: 0.25)]
                : [Color(red: 0.15, green: 0.22, blue: 0.35), Color(red: 0.20, green: 0.27, blue: 0.41)]

        // 눈
        case (.snow, .day):
            return isDarkTheme
                ? [Color(red: 0.14, green: 0.21, blue: 0.30), Color(red: 0.20, green: 0.27, blue: 0.36)]
                : [Color(red: 0.84, green: 0.91, blue: 0.98), Color(red: 0.93, green: 0.96, blue: 1.0)]
        case (.snow, .afternoon):
            return isDarkTheme
                ? [Color(red: 0.20, green: 0.19, blue: 0.29), Color(red: 0.28, green: 0.22, blue: 0.29)]
                : [Color(red: 0.86, green: 0.84, blue: 0.94), Color(red: 0.95, green: 0.87, blue: 0.90)]
        case (.snow, .night):
            return isDarkTheme
                ? [Color(red: 0.09, green: 0.13, blue: 0.23), Color(red: 0.13, green: 0.18, blue: 0.29)]
                : [Color(red: 0.19, green: 0.26, blue: 0.40), Color(red: 0.25, green: 0.32, blue: 0.47)]

        // 천둥번개
        case (.thunderstorm, .day):
            return isDarkTheme
                ? [Color(red: 0.11, green: 0.14, blue: 0.21), Color(red: 0.17, green: 0.19, blue: 0.26)]
                : [Color(red: 0.56, green: 0.62, blue: 0.72), Color(red: 0.65, green: 0.68, blue: 0.77)]
        case (.thunderstorm, .afternoon):
            return isDarkTheme
                ? [Color(red: 0.16, green: 0.12, blue: 0.22), Color(red: 0.24, green: 0.16, blue: 0.23)]
                : [Color(red: 0.57, green: 0.53, blue: 0.67), Color(red: 0.69, green: 0.58, blue: 0.64)]
        case (.thunderstorm, .night):
            return isDarkTheme
                ? [Color(red: 0.06, green: 0.07, blue: 0.15), Color(red: 0.12, green: 0.10, blue: 0.21)]
                : [Color(red: 0.14, green: 0.15, blue: 0.27), Color(red: 0.22, green: 0.19, blue: 0.33)]
        }
    }

    private func drawEffect(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        switch condition {
        case .clear:
            switch period {
            case .day:
                drawSunbeams(context: &context, size: size, time: time, isSunset: false)
            case .afternoon:
                drawSunbeams(context: &context, size: size, time: time, isSunset: true)
            case .night:
                drawStars(context: &context, size: size, time: time)
            }
        case .cloudy, .fog:
            drawClouds(context: &context, size: size, time: time)
        case .rain:
            drawRain(context: &context, size: size, time: time, count: 38)
        case .snow:
            drawSnow(context: &context, size: size, time: time)
        case .thunderstorm:
            drawRain(context: &context, size: size, time: time, count: 46)
            drawLightning(context: &context, size: size, time: time)
        }
    }

    private func drawSunbeams(context: inout GraphicsContext, size: CGSize, time: TimeInterval, isSunset: Bool) {
        let pulse = 0.5 + 0.5 * sin(time * 0.9)
        let center = CGPoint(x: size.width * 0.82, y: isSunset ? size.height * 0.65 : size.height * 0.25)
        let radius = max(size.height * 2.2, 110)
        let baseColor = isSunset ? Color.orange : Color.yellow
        let sunColor = baseColor.opacity(isDarkTheme ? 0.18 + 0.08 * pulse : 0.28 + 0.10 * pulse)

        context.drawLayer { layer in
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            layer.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(colors: [sunColor, .clear]),
                    center: center,
                    startRadius: 2,
                    endRadius: radius
                )
            )
        }
    }

    private func drawStars(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let count = 26
        for i in 0..<count {
            let fx = pseudoRandom(seed: i * 17 + 3)
            let fy = pseudoRandom(seed: i * 31 + 7)
            let phase = pseudoRandom(seed: i * 13 + 11) * .pi * 2
            let alpha = 0.25 + 0.65 * (0.5 + 0.5 * sin(time * 1.6 + phase))
            let radius = 0.9 + pseudoRandom(seed: i * 5 + 1) * 1.1
            let point = CGRect(
                x: fx * size.width - radius,
                y: fy * size.height - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.fill(Path(ellipseIn: point), with: .color(.white.opacity(alpha)))
        }
    }

    private func drawClouds(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let opacity: Double
        if period == .night {
            opacity = isDarkTheme ? 0.12 : 0.18
        } else {
            opacity = isDarkTheme ? 0.12 : 0.40
        }
        let cloudColor = (period == .afternoon ? Color(red: 1.0, green: 0.90, blue: 0.84) : Color.white)
            .opacity(opacity)

        let count = 6
        for i in 0..<count {
            let speed = 10.0 + Double(i % 3) * 5.0
            let width = 110.0 + Double(i % 3) * 45.0
            let height = 28.0 + Double(i % 2) * 10.0
            let offset = (time * speed + Double(i) * 180.0)
                .truncatingRemainder(dividingBy: size.width + width * 2) - width
            let y = 4.0 + pseudoRandom(seed: i * 19 + 5) * max(10.0, size.height - height)
            let rect = CGRect(x: offset, y: y, width: width, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: height / 2), with: .color(cloudColor))
        }
    }

    private func drawRain(context: inout GraphicsContext, size: CGSize, time: TimeInterval, count: Int) {
        let useLightDrops = isDarkTheme || period == .night || condition == .thunderstorm
        let dropColor = useLightDrops
            ? Color.white.opacity(0.35)
            : Color(red: 0.20, green: 0.42, blue: 0.68).opacity(0.36)

        for i in 0..<count {
            let baseX = pseudoRandom(seed: i * 23 + 1) * (size.width + 60)
            let speed = 75.0 + pseudoRandom(seed: i * 7 + 3) * 55.0
            let progress = (time * speed + pseudoRandom(seed: i * 11 + 9) * 120.0)
                .truncatingRemainder(dividingBy: size.height + 24.0)
            let y = progress - 14.0
            let x = baseX - progress * 0.28

            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - 3.5, y: y + 10.0))
            context.stroke(path, with: .color(dropColor), lineWidth: 1.1)
        }
    }

    private func drawSnow(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let flakeColor = Color.white.opacity(isDarkTheme || period == .night ? 0.78 : 0.88)
        let count = 30
        for i in 0..<count {
            let baseX = pseudoRandom(seed: i * 29 + 2) * size.width
            let speed = 18.0 + pseudoRandom(seed: i * 13 + 5) * 16.0
            let y = (time * speed + pseudoRandom(seed: i * 17 + 8) * 100.0)
                .truncatingRemainder(dividingBy: size.height + 12.0) - 6.0
            let sway = sin(time * 1.4 + Double(i)) * 7.0
            let r = 1.4 + pseudoRandom(seed: i * 3 + 4) * 1.8
            let rect = CGRect(x: baseX + sway - r, y: y - r, width: r * 2, height: r * 2)
            context.fill(Path(ellipseIn: rect), with: .color(flakeColor))
        }
    }

    private func drawLightning(context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let cycle = time.truncatingRemainder(dividingBy: 5.5)
        if cycle > 5.25 {
            let flashAlpha = 0.26 * (1.0 - (cycle - 5.25) / 0.25)
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .color(Color.white.opacity(max(0, flashAlpha)))
            )
        }
    }

    private func pseudoRandom(seed: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + 78.233) * 43758.5453
        return x - floor(x)
    }
}

/// `NSWindow`의 타이틀바를 투명화하고 콘텐츠 영역을 상단 바 뒤까지 확장해 날씨 배경이 보이도록 설정하는 헬퍼
struct WindowTitlebarConfigurator: NSViewRepresentable {
    let transparentTitlebar: Bool

    final class Coordinator: NSObject {
        @objc func hideApp(_ sender: Any?) {
            NSApp.hide(nil)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            configure(window: view.window, coordinator: context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configure(window: nsView.window, coordinator: context.coordinator)
        }
    }

    private func configure(window: NSWindow?, coordinator: Coordinator) {
        guard let window else { return }
        AppDelegate.mainChatWindow = window
        window.titlebarAppearsTransparent = transparentTitlebar
        if transparentTitlebar {
            window.styleMask.insert(.fullSizeContentView)
        }
        if let closeButton = window.standardWindowButton(.closeButton) {
            closeButton.target = coordinator
            closeButton.action = #selector(Coordinator.hideApp(_:))
        }
    }
}

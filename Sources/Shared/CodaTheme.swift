import SwiftUI
import WidgetKit

/// Warm Claude-inspired palette (clay accent on cream / charcoal), used by the Mac popover,
/// the iPhone app and every widget. Geodesic's Google palette played the same role.
enum CodaTheme {
    static let clay = Color(red: 0.851, green: 0.467, blue: 0.341)        // #D97757
    static let clayLight = Color(red: 0.898, green: 0.584, blue: 0.475)   // #E59579
    static let amber = Color(red: 0.902, green: 0.624, blue: 0.180)       // #E69F2E
    static let amberText = Color(red: 0.741, green: 0.459, blue: 0.039)
    static let red = Color(red: 0.820, green: 0.271, blue: 0.231)         // #D1453B
    static let redLight = Color(red: 0.937, green: 0.502, blue: 0.459)
    static let sage = Color(red: 0.341, green: 0.584, blue: 0.396)        // pace "ahead"

    /// Ring / bar fill: red → amber at the very bottom, clay for the rest (0% … 100% left).
    private static let stops: [Gradient.Stop] = [
        .init(color: red, location: 0.00),
        .init(color: amber, location: 0.09),
        .init(color: clay, location: 0.22),
        .init(color: clay, location: 1.00)
    ]

    static let usageLinear = LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)

    static let usageAngular = AngularGradient(
        gradient: Gradient(stops: stops),
        center: .center,
        startAngle: .degrees(0),
        endAngle: .degrees(360)
    )

    // Light surfaces
    static let lightBgTop = Color(red: 0.980, green: 0.976, blue: 0.961)      // #FAF9F5
    static let lightBgBottom = Color(red: 0.941, green: 0.933, blue: 0.902)   // #F0EEE6
    static let lightCard = Color(red: 0.996, green: 0.992, blue: 0.984)
    static let lightBorder = Color(red: 0.890, green: 0.875, blue: 0.827)     // #E3DFD3
    static let lightTrack = Color(red: 0.910, green: 0.894, blue: 0.851)      // #E8E4D9
    static let lightInkPrimary = Color(red: 0.122, green: 0.118, blue: 0.114) // #1F1E1D
    static let lightInkSecondary = Color(red: 0.369, green: 0.365, blue: 0.349)
    static let lightInkTertiary = Color(red: 0.541, green: 0.529, blue: 0.502)

    // Dark surfaces
    static let darkBgTop = Color(red: 0.149, green: 0.149, blue: 0.141)       // #262624
    static let darkBgBottom = Color(red: 0.122, green: 0.118, blue: 0.114)    // #1F1E1D
    static let darkCard = Color(red: 0.188, green: 0.188, blue: 0.180)        // #30302E
    static let darkBorder = Color(red: 0.243, green: 0.243, blue: 0.227)      // #3E3E3A
    static let darkTrack = Color(red: 0.227, green: 0.227, blue: 0.216)       // #3A3A37
    static let darkInkPrimary = Color(red: 0.941, green: 0.933, blue: 0.902)  // #F0EEE6
    static let darkInkSecondary = Color(red: 0.718, green: 0.710, blue: 0.675)
    static let darkInkTertiary = Color(red: 0.541, green: 0.529, blue: 0.502)

    static func statusColor(for window: UsageWindow?, now: Date, isDark: Bool) -> Color {
        guard let window else { return isDark ? darkInkTertiary : lightInkTertiary }
        switch window.healthTier(now: now) {
        case .healthy: return isDark ? clayLight : clay
        case .warning: return isDark ? amber : amberText
        case .critical: return isDark ? redLight : red
        case .unavailable: return isDark ? darkInkTertiary : lightInkTertiary
        }
    }

    static func dotColor(for window: UsageWindow?, now: Date) -> Color {
        guard let window else { return lightInkTertiary }
        switch window.healthTier(now: now) {
        case .healthy: return clay
        case .warning: return amber
        case .critical: return red
        case .unavailable: return lightInkTertiary
        }
    }
}

/// Concentric dual-ring gauge: outer = 5-hour session, inner = weekly. Rings show what's left.
struct DualRingGaugeView<Center: View>: View {
    let fiveHour: UsageWindow?
    let weekly: UsageWindow?
    let now: Date
    let size: CGFloat
    let lineWidth: CGFloat
    let monochrome: Bool
    let trackColor: Color
    @ViewBuilder let center: () -> Center

    var body: some View {
        let innerSize = max(12, size - (lineWidth * 2.55))
        ZStack {
            ringLayer(window: fiveHour, diameter: size)
            ringLayer(window: weekly, diameter: innerSize)
            center()
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func ringLayer(window: UsageWindow?, diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: lineWidth)
                .frame(width: diameter, height: diameter)

            if let window, window.remainingFraction(now: now) > 0 {
                let fraction = max(0.03, window.remainingFraction(now: now))
                let isFull = fraction >= 0.995

                if monochrome {
                    Circle()
                        .trim(from: 0, to: isFull ? 1.0 : fraction)
                        .stroke(.primary, style: StrokeStyle(lineWidth: lineWidth, lineCap: isFull ? .butt : .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter, height: diameter)
                        .widgetAccentable()
                } else {
                    Circle()
                        .trim(from: 0, to: isFull ? 1.0 : fraction)
                        .stroke(CodaTheme.usageAngular, style: StrokeStyle(lineWidth: lineWidth, lineCap: isFull ? .butt : .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: diameter, height: diameter)

                    // Cover the 12 o'clock round start cap with the gradient's start colour.
                    if !isFull {
                        Circle()
                            .fill(CodaTheme.red)
                            .frame(width: lineWidth, height: lineWidth)
                            .offset(y: -diameter / 2)
                    }
                }
            }
        }
    }
}

/// Horizontal "left" bar with an even-pace marker, used in the medium widget, popover and iPhone app.
struct UsageBarView: View {
    let window: UsageWindow?
    let now: Date
    let monochrome: Bool
    let trackColor: Color
    let cutoutColor: Color
    let isDark: Bool
    var height: CGFloat = 6.5

    var body: some View {
        GeometryReader { geo in
            let totalW = max(1, geo.size.width)
            let fraction = window?.remainingFraction(now: now) ?? 0
            let fillW = max(height, totalW * fraction)
            let pace = window?.expectedRemainingFraction(now: now)

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(trackColor)
                    .frame(height: height)

                if window != nil, fraction > 0 {
                    if monochrome {
                        Capsule(style: .continuous)
                            .fill(.primary)
                            .frame(width: fillW, height: height)
                            .widgetAccentable()
                    } else {
                        CodaTheme.usageLinear
                            .frame(width: totalW, height: height)
                            .frame(width: fillW, height: height, alignment: .leading)
                            .clipShape(Capsule(style: .continuous))
                    }
                }

                if let pace, let delta = window?.paceDelta(now: now) {
                    let x = min(max(3.5, totalW * pace), totalW - 3.5)
                    let accent: Color = delta >= 0 ? CodaTheme.sage : (isDark ? CodaTheme.amber : CodaTheme.amberText)
                    if monochrome {
                        Capsule(style: .continuous)
                            .fill(.primary)
                            .frame(width: 2.8, height: height * 1.85)
                            .position(x: x, y: geo.size.height / 2)
                            .widgetAccentable()
                    } else {
                        Capsule(style: .continuous)
                            .fill(cutoutColor)
                            .frame(width: 6.5, height: height * 1.9)
                            .position(x: x, y: geo.size.height / 2)
                        Capsule(style: .continuous)
                            .fill(accent)
                            .frame(width: 2.8, height: height * 1.85)
                            .position(x: x, y: geo.size.height / 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: height * 2)
    }
}

/// "+12% pace" / "−8% pace" pill.
struct PacePill: View {
    let delta: Int
    let monochrome: Bool

    var body: some View {
        let text = delta >= 0 ? "+\(delta)% pace" : "\(delta)% pace"
        if monochrome {
            Text(text)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .monospacedDigit()
                .padding(.horizontal, 6)
                .padding(.vertical, 1.75)
                .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.16)))
                .fixedSize()
                .widgetAccentable()
        } else {
            Text(text)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.75)
                .background(
                    Capsule(style: .continuous)
                        .fill(delta >= 0 ? Color(red: 0.255, green: 0.478, blue: 0.302) : Color(red: 0.776, green: 0.427, blue: 0.075))
                )
                .fixedSize()
        }
    }
}

import AppKit

public enum MenuBarIconRenderer {
    /// Renders a 17×17 pt Retina menu bar ring gauge:
    /// - `.dual`: outer ring = 5-hour session, inner ring = weekly limit (both show what's left)
    /// - `.singleLowest`: one bold ring = whichever window has less left
    /// - `.glyph`: the Coda mark (dimmed while the first load is in flight)
    @MainActor
    public static func makeDualRingImage(
        snapshot: UsageSnapshot?,
        style: MenuBarRingStyle = .dual,
        isInitialLoading: Bool = false
    ) -> NSImage {
        let size = style == .glyph ? NSSize(width: 18, height: 17) : NSSize(width: 17, height: 17)
        let now = Date()
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            // Template images use alpha only; macOS tints them dark on light menu bars and white on dark menu bars.
            let trackColor = NSColor.black.withAlphaComponent(0.28)
            let activeColor = NSColor.black

            switch style {
            case .markRing:
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                let radius: CGFloat = 7.55
                let lineWidth: CGFloat = 1.5
                let fraction = snapshot?.bottleneck(now: now)?.remainingFraction(now: now)
                if let fraction, fraction > 0.001 {
                    drawTrackCircle(center: center, radius: radius, lineWidth: lineWidth, color: trackColor)
                    drawProgressArc(center: center, radius: radius, lineWidth: lineWidth, fraction: fraction, color: activeColor)
                } else {
                    // No data yet, or nothing left: a dotted track (Concept 1, 0%).
                    let dots = NSBezierPath()
                    dots.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
                    dots.lineWidth = lineWidth
                    dots.lineCapStyle = .round
                    dots.setLineDash([0.01, 2.6], count: 2, phase: 0)
                    NSColor.black.withAlphaComponent(isInitialLoading ? 0.45 : 0.7).setStroke()
                    dots.stroke()
                }
                context.setFillColor(NSColor.black.cgColor)
                CodaGlyph.fill(in: context, center: center, tile: 10.2 / CodaGlyph.height, weight: .ringInset)

            case .glyph:
                // 16 pt tall mark, lighter and wider than the app icon.
                let alpha: CGFloat = (snapshot == nil && isInitialLoading) ? 0.5 : 1.0
                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                context.setFillColor(NSColor.black.withAlphaComponent(alpha).cgColor)
                CodaGlyph.fill(
                    in: context,
                    center: center,
                    tile: 16.0 / CodaGlyph.height,
                    weight: .menuBar
                )

            case .singleLowest:
                let radius: CGFloat = 6.55
                let strokeWidth: CGFloat = 2.65
                drawTrackCircle(center: center, radius: radius, lineWidth: strokeWidth, color: trackColor)

                if let bottleneck = snapshot?.bottleneck(now: now) {
                    drawProgressArc(
                        center: center,
                        radius: radius,
                        lineWidth: strokeWidth,
                        fraction: bottleneck.remainingFraction(now: now),
                        color: activeColor
                    )
                } else if isInitialLoading {
                    drawProgressArc(
                        center: center,
                        radius: radius,
                        lineWidth: strokeWidth,
                        fraction: 0.28,
                        color: NSColor.black.withAlphaComponent(0.70)
                    )
                }

            case .dual:
                let outerRadius: CGFloat = 7.0
                let innerRadius: CGFloat = 3.85
                let strokeWidth: CGFloat = 2.15

                drawTrackCircle(center: center, radius: outerRadius, lineWidth: strokeWidth, color: trackColor)
                drawTrackCircle(center: center, radius: innerRadius, lineWidth: strokeWidth, color: trackColor)

                if let snapshot {
                    if let fiveHour = snapshot.fiveHour {
                        drawProgressArc(
                            center: center,
                            radius: outerRadius,
                            lineWidth: strokeWidth,
                            fraction: fiveHour.remainingFraction(now: now),
                            color: activeColor
                        )
                    }

                    if let weekly = snapshot.weekly {
                        drawProgressArc(
                            center: center,
                            radius: innerRadius,
                            lineWidth: strokeWidth,
                            fraction: weekly.remainingFraction(now: now),
                            color: activeColor
                        )
                    }
                } else if isInitialLoading {
                    drawProgressArc(
                        center: center,
                        radius: outerRadius,
                        lineWidth: strokeWidth,
                        fraction: 0.28,
                        color: NSColor.black.withAlphaComponent(0.70)
                    )
                }
            }

            return true
        }

        image.isTemplate = true
        return image
    }

    private static func drawTrackCircle(
        center: NSPoint,
        radius: CGFloat,
        lineWidth: CGFloat,
        color: NSColor
    ) {
        let path = NSBezierPath()
        path.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        path.lineWidth = lineWidth
        color.setStroke()
        path.stroke()
    }

    private static func drawProgressArc(
        center: NSPoint,
        radius: CGFloat,
        lineWidth: CGFloat,
        fraction: Double,
        color: NSColor
    ) {
        guard fraction > 0.001 else { return }

        let path = NSBezierPath()
        path.lineWidth = lineWidth
        path.lineCapStyle = .round

        if fraction >= 0.995 {
            path.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        } else {
            let visibleFraction = max(fraction, 0.045)
            let startAngle: CGFloat = 90.0
            let endAngle: CGFloat = 90.0 - CGFloat(visibleFraction * 360.0)
            path.appendArc(
                withCenter: center,
                radius: radius,
                startAngle: startAngle,
                endAngle: endAngle,
                clockwise: true
            )
        }

        color.setStroke()
        path.stroke()
    }

    public static func nsColor(for tier: UsageHealthTier) -> NSColor {
        switch tier {
        case .healthy:
            return NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.45, alpha: 1.0)
        case .warning:
            return NSColor(calibratedRed: 0.98, green: 0.64, blue: 0.14, alpha: 1.0)
        case .critical:
            return NSColor(calibratedRed: 0.96, green: 0.30, blue: 0.30, alpha: 1.0)
        case .unavailable:
            return NSColor.gray.withAlphaComponent(0.45)
        }
    }
}

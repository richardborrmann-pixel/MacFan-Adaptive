import SwiftUI

/// A technical illustration, not a photorealistic model or a tachometer animation.
/// The outer ring shows measured relative speed; rotation is deliberately symbolic.
struct TechnicalFanGauge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let load: Double
    let running: Bool
    let windowVisible: Bool

    private var ratio: Double { load.isFinite ? min(1, max(0, load)) : 0 }

    var body: some View {
        ZStack {
            Circle().fill(.secondary.opacity(0.06))
            Circle().strokeBorder(.secondary.opacity(0.35), lineWidth: 1)
            FanGauge(load: ratio, lineWidth: 5)
                .padding(5)
            Circle().strokeBorder(.secondary.opacity(0.25), lineWidth: 1)
                .padding(15)
            if running && windowVisible && !reduceMotion {
                // A low frame rate keeps the visual inexpensive. No extra hardware polling.
                TimelineView(.animation(minimumInterval: 0.1)) { context in
                    let period = 4.8 - 2.2 * ratio
                    FanRotor()
                        .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: period) / period * 360))
                        .padding(23)
                }
            } else {
                FanRotor().padding(23)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct FanRotor: View {
    var body: some View {
        ZStack {
            ForEach(0..<9) { index in
                FanBlade()
                    .fill(.secondary.opacity(0.75))
                    .rotationEffect(.degrees(Double(index) * 40))
            }
            Circle().fill(.background.secondary).frame(width: 23, height: 23)
            Circle().strokeBorder(.secondary.opacity(0.65), lineWidth: 1)
                .frame(width: 23, height: 23)
            Circle().fill(.secondary.opacity(0.55)).frame(width: 9, height: 9)
        }
    }
}

/// One stylized curved blade, rotated symmetrically around the hub.
private struct FanBlade: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: p(0.45, 0.42))
        path.addQuadCurve(to: p(0.58, 0.04), control: p(0.23, 0.08))
        path.addQuadCurve(to: p(0.57, 0.44), control: p(0.78, 0.22))
        path.closeSubpath()
        return path
    }
}

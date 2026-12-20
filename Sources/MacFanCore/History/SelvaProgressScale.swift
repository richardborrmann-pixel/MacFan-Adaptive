/// Pure display geometry shared with PrintControl's Selva panorama.
/// Never computes, stores or changes any learning progress.
public enum SelvaProgressScale {
    public static let markers: [Double] = [0.12, 0.30, 0.484, 0.668, 0.86]

    public static func position(for percent: Int, markers proposed: [Double] = SelvaProgressScale.markers) -> Double {
        let markers = normalized(proposed)
        let clamped = min(100, max(0, percent))
        let index = min(3, clamped / 25)
        let fraction = Double(clamped - index * 25) / 25
        return markers[index] + (markers[index + 1] - markers[index]) * fraction
    }

    /// Last fully reached milestone. Intermediate values do not unlock the next stage.
    public static func reachedStage(for percent: Int) -> Int {
        min(100, max(0, percent)) / 25
    }

    /// The opaque reveal cover begins before the midpoint to the next stage.
    /// Fade on the reached side to reduce glimpses of the next unreached subject.
    /// 100% returns an empty cover at the right edge.
    public static func shadeFade(for percent: Int, markers proposed: [Double] = SelvaProgressScale.markers) -> ClosedRange<Double> {
        let stage = reachedStage(for: percent)
        guard stage < 4 else { return 1...1 }
        let markers = normalized(proposed)
        let gap = markers[stage + 1] - markers[stage]
        let concealAt = markers[stage] + gap * 0.43
        let fadeWidth = min(0.055, gap / 4)
        return (concealAt - fadeWidth)...concealAt
    }

    private static func normalized(_ proposed: [Double]) -> [Double] {
        let valid = proposed.count == 5 &&
            proposed.allSatisfy({ $0.isFinite && (0...1).contains($0) }) &&
            zip(proposed, proposed.dropFirst()).allSatisfy({ $0.0 < $0.1 })
        return valid ? proposed : Self.markers
    }

    public static func shouldAnimate(enabled: Bool, reduceMotion: Bool, visible: Bool) -> Bool {
        enabled && !reduceMotion && visible
    }
}

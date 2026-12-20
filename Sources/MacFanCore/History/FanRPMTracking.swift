import Foundation

/// Passive comparison of measured RPM with the reported SMC target.
/// Not a hardware health verdict: the firmware may change the target between readings.
public struct FanRPMDeviation: Equatable, Sendable {
    public let rpm: Double
    public let fraction: Double

    public init?(fan: FanStatus) {
        guard let target = fan.targetRPM, target.isFinite, target >= 1, target < 100_000,
              fan.currentRPM.isFinite, fan.currentRPM >= 0, fan.currentRPM < 100_000 else { return nil }
        rpm = fan.currentRPM - target
        fraction = rpm / target
    }
}

/// A bounded, recent sample window under nearly constant SMC target and mode.
/// Values describe the observed RPM span, not bearing wear or airflow.
public struct FanRPMTracking: Sendable {
    private struct Sample: Sendable {
        let date: Date
        let actual: Double
        let target: Double
        let manual: Bool
    }

    private var samples: [Sample] = []
    private var latest: Sample?
    private var settlingTarget: Double?
    private var nearTargetSince: Date?
    private var nearTargetCount = 0
    private var settled = false
    private static let maximumSamples = 64
    private static let windowDuration: TimeInterval = 60
    private static let maximumGap: TimeInterval = 20
    private static let targetTolerance = 10.0
    /// Presentation-only qualification, not a hardware safety limit.
    private static let settlingDuration: TimeInterval = 10

    public init() {}

    /// A valid rotating fan has not yet qualified for a new comparison window.
    public var isSettling: Bool { latest != nil && !settled }

    private mutating func reset() {
        samples.removeAll(keepingCapacity: true)
        latest = nil
        settlingTarget = nil
        nearTargetSince = nil
        nearTargetCount = 0
        settled = false
    }

    public mutating func record(_ fan: FanStatus, at date: Date) {
        guard date.timeIntervalSinceReferenceDate.isFinite,
              FanRPMDeviation(fan: fan) != nil,
              let target = fan.targetRPM, fan.currentRPM > 0 else {
            // A stopped fan (including a positive target with zero actual RPM)
            // must never contribute to a rotating stability window.
            reset()
            return
        }

        if let latest {
            let elapsed = date.timeIntervalSince(latest.date)
            if elapsed <= 0 || elapsed > Self.maximumGap || latest.manual != fan.isManual ||
                abs(latest.target - target) > Self.targetTolerance {
                reset()
            }
        }
        samples.removeAll { date.timeIntervalSince($0.date) > Self.windowDuration }
        // Compare with every retained target, so slow drift cannot evade the gate.
        if samples.contains(where: { abs($0.target - target) > Self.targetTolerance }) ||
            (!settled && settlingTarget.map { abs($0 - target) > Self.targetTolerance } == true) {
            reset()
        }

        let sample = Sample(date: date, actual: fan.currentRPM, target: target, manual: fan.isManual)
        latest = sample
        if !settled {
            if settlingTarget == nil { settlingTarget = target }
            // Only open a new measurement window after observed speeds have stayed
            // near the reported target for at least 10 seconds. Real deviation remains
            // visible at all times. Once qualified, do NOT filter subsequent deviations.
            let tolerance = max(100.0, target * 0.05)
            if abs(fan.currentRPM - target) <= tolerance {
                if nearTargetSince == nil { nearTargetSince = date }
                nearTargetCount += 1
                if nearTargetCount >= 3, let since = nearTargetSince,
                   date.timeIntervalSince(since) >= Self.settlingDuration {
                    settled = true
                }
            } else {
                nearTargetSince = nil
                nearTargetCount = 0
            }
            guard settled else { return }
        }

        samples.append(sample)
        if samples.count > Self.maximumSamples {
            samples.removeFirst(samples.count - Self.maximumSamples)
        }
    }

    /// Peak-to-peak measured RPM at near-constant target over recent samples.
    /// Requires >= 3 readings spanning >= 10 seconds. No interpolation over missing data.
    public var observedSpanRPM: Double? {
        guard samples.count >= 3, let first = samples.first, let last = samples.last,
              last.date.timeIntervalSince(first.date) >= 10,
              let low = samples.map(\.actual).min(), let high = samples.map(\.actual).max() else { return nil }
        return high - low
    }
}

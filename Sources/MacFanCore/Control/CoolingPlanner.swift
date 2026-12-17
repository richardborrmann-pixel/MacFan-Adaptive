import Foundation

public enum CoolingDecision: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// The user picked Automatic.
        case userChoice
        /// A part is critically hot; macOS's own controller is the safest place to be.
        case emergency
        /// The curve's temperature source isn't reporting.
        case noData
    }

    /// Fans belong to macOS.
    case system(Reason)
    /// Run every fan at `speed` (0…1 of its range). `temperature` is what the curve read, if any.
    case manual(speed: Double, temperature: Double?)
}

/// Decides, once per tick, what the fans should do. Pure logic: no I/O, fully testable.
///
/// Missing data is never read as good news: without readings from safety-relevant sensors
/// an emergency stays an emergency, and Fixed Speed and Smart Curve hand the fans back.
public struct CoolingPlanner: Sendable {
    public private(set) var isInEmergency = false
    private var governor = SpeedGovernor()
    private var adaptive = AdaptiveCooling()
    /// Remaining time of the current adaptive takeover delay, for display only.
    public var adaptiveWaitingSeconds: Int? { adaptive.waitingSeconds }
    private var previousSettings: CoolingSettings?
    /// Every category that has reported so far, to tell "this Mac has no GPU sensor" apart
    /// from "the GPU sensor stopped reporting".
    private var observedCategories: Set<SensorCategory> = []
    private var observedSafetySensors: Set<String> = []

    public init() {}

    public mutating func decide(settings: CoolingSettings, snapshot: HardwareSnapshot) -> CoolingDecision {
        if previousSettings != settings {
            adaptive.reset()
            governor.reset()
            previousSettings = settings
        }
        let safetyReadings = snapshot.readings.filter {
            $0.sensor.isIdentified &&
            $0.sensor.category.isSafetyRelevant &&
            SensorCatalog.isPlausible(celsius: $0.celsius)
        }
        let currentSafetySensors = Set(
            safetyReadings.map { $0.sensor.id }
        )
        observedSafetySensors.formUnion(currentSafetySensors)

        let hasSafetyData = !safetyReadings.isEmpty
            && observedSafetySensors.isSubset(
                of: currentSafetySensors
            )
        // A hot reading can raise an emergency even when another sensor is missing.
        if SafetyPolicy.isEmergency(safetyReadings, wasInEmergency: isInEmergency) {
            isInEmergency = true
        } else if hasSafetyData {
            isInEmergency = false
        }
        let previouslyObserved = observedCategories
        observedCategories.formUnion(snapshot.readings.filter(\.sensor.isIdentified).map(\.sensor.category))

        if settings.mode == .automatic {
            governor.reset()
            return .system(.userChoice)
        }
        // Max is already the strongest cooling there is, so it never needs rescuing.
        if isInEmergency, settings.mode != .max {
            adaptive.reset()
            governor.reset()
            return .system(.emergency)
        }

        switch settings.mode {
        case .automatic:
            return .system(.userChoice)

        case .max:
            // Needs no data: there's nothing stronger to fall back to.
            return .manual(speed: 1, temperature: nil)

        case .fixed:
            guard hasSafetyData else { return .system(.noData) }
            return .manual(speed: settings.fixedSpeed.clamped(to: 0...1), temperature: nil)

        case .curve:
            if settings.source == .imacProComponents {
                guard hasSafetyData,
                      let details = ComponentCurves.details(settings: settings, snapshot: snapshot),
                      let target = details.map(\.speed).max(),
                      target.isFinite, (0...1).contains(target)
                else {
                    adaptive.reset()
                    governor.reset()
                    return .system(.noData)
                }
                return adaptive.decide(preset: settings.preset, details: details,
                                       target: target, snapshot: snapshot)
            }

            guard hasSafetyData,
                  let temperature = settings.source.temperature(in: snapshot, previouslyObserved: previouslyObserved)
            else {
                governor.reset()
                return .system(.noData)
            }
            let target = settings.activeCurve.speed(at: temperature)
            let speed = governor.next(target: target, at: snapshot.date)
            return .manual(speed: speed, temperature: temperature)
        }
    }
}

/// Smooths curve output so fans don't hunt up and down with every reading.
///
/// - Speeding up is immediate: when it gets hotter, cooling must not lag.
/// - Slowing down is gradual (`maximumDecreasePerSecond`), which also sounds calmer.
/// - Changes smaller than `deadband` are ignored.
public struct SpeedGovernor: Sendable {
    public var maximumDecreasePerSecond = 0.04
    public var deadband = 0.02

    private var current: Double?
    private var lastUpdate: Date?

    public init() {}

    public mutating func next(target: Double, at now: Date) -> Double {
        defer { lastUpdate = now }
        guard let current, let lastUpdate else {
            self.current = target
            return target
        }

        let elapsed = max(0, now.timeIntervalSince(lastUpdate))
        let value: Double
        if target > current {
            value = target
        } else if current - target <= deadband {
            value = current
        } else {
            value = max(target, current - maximumDecreasePerSecond * elapsed)
        }
        self.current = value
        return value
    }

    public mutating func reset() {
        current = nil
        lastUpdate = nil
    }
}

/// When to stop experimenting and let macOS take over.
public enum SafetyPolicy {
    /// Once in an emergency, stay there until temperatures fall this far below critical.
    public static let recoveryMargin = 5.0

    public static func isEmergency(_ readings: [SensorReading], wasInEmergency: Bool) -> Bool {
        readings.contains { reading in
            let category = reading.sensor.category
            guard reading.sensor.isIdentified, category.isSafetyRelevant else { return false }
            let limit = category.thresholds.critical - (wasInEmergency ? recoveryMargin : 0)
            return reading.celsius >= limit
        }
    }
}


// MARK: Adaptive iMac Pro component profiles

private struct AdaptiveCooling: Sendable {
    private(set) var waitingSeconds: Int?
    private var hotSince: Date?
    private var coolSince: Date?
    private var lastTick: Date?
    private var activeSince: Date?
    private var referenceRPM: Double?
    private var commandedRPM: [Int: Double] = [:]
    private var previousTemperatures: [SensorCategory: Double] = [:]
    private var previousCommandDate: Date?

    mutating func reset() { self = AdaptiveCooling() }

    mutating func decide(preset: CurvePreset, details: [ComponentCurves.Demand],
                         target: Double, snapshot: HardwareSnapshot) -> CoolingDecision {
        waitingSeconds = nil
        let now = snapshot.date
        let fans = snapshot.fans
        guard fans.count == 2, Set(fans.map(\.index)) == Set([0, 1]),
              fans.allSatisfy({ fan in
                  fan.hasKnownLimits && fan.minimumRPM.isFinite && fan.maximumRPM.isFinite &&
                  fan.minimumRPM > 0 && fan.maximumRPM > fan.minimumRPM &&
                  fan.currentRPM.isFinite && fan.currentRPM >= 0 &&
                  fan.targetRPM.map { $0.isFinite && $0 >= fan.minimumRPM && $0 <= fan.maximumRPM } == true
              }) else {
            reset()
            return .system(.noData)
        }
        if let lastTick {
            let gap = now.timeIntervalSince(lastTick)
            if gap < 0 || gap > 10 { reset(); return .system(.userChoice) }
        }
        lastTick = now
        let offset: Double
        let delay: TimeInterval
        let riseRPMPerSecond: Double
        switch preset {
        case .quiet: offset = 0; delay = 20; riseRPMPerSecond = 25
        case .balanced: offset = 3; delay = 10; riseRPMPerSecond = 50
        case .performance: offset = 6; delay = 4; riseRPMPerSecond = 100
        case .custom: reset(); return .system(.noData)
        }
        let limits: [SensorCategory: Double] = [
            .cpu: 78, .gpu: 70, .memory: 72, .storage: 55, .power: 70
        ]
        let hot = details.contains { d in
            d.temperature >= (limits[d.category] ?? 100) - offset
        }
        let cool = details.allSatisfy { d in
            d.temperature <= (limits[d.category] ?? 100) - offset - 3
        }
        let allAuto = fans.allSatisfy { !$0.isManual }
        let allManual = fans.allSatisfy { $0.isManual }
        guard allAuto || allManual else { reset(); return .system(.noData) }

        if let began = activeSince, let floorRPM = referenceRPM, allManual {
            // No Apple shadow target while manual. Re-sample Apple periodically.
            if now.timeIntervalSince(began) >= 120 {
                reset(); return .system(.userChoice)
            }
            if cool {
                if coolSince == nil { coolSince = now }
                if now.timeIntervalSince(coolSince ?? now) >= 30 {
                    reset(); return .system(.userChoice)
                }
            } else { coolSince = nil }
            guard let previousCommandDate else { reset(); return .system(.noData) }
            let elapsed = now.timeIntervalSince(previousCommandDate)
            guard elapsed.isFinite, elapsed >= 0, elapsed <= 10 else {
                reset(); return .system(.userChoice)
            }
            // Conservative experimental hand-back: do not slow a needed cooling response.
            if details.contains(where: { d in
                let increase = d.temperature - (previousTemperatures[d.category] ?? d.temperature)
                return d.temperature >= d.category.thresholds.critical - 5 ||
                    (increase >= 2 && (elapsed == 0 || increase / elapsed >= 0.5))
            }) {
                reset(); return .system(.userChoice)
            }
            // A common normalized speed must satisfy every fan's absolute RPM bounds.
            // Recompute from the last command, not the changing SMC maximum or actual RPM.
            var lower = 0.0
            var upper = 1.0
            for fan in fans {
                guard let previous = commandedRPM[fan.index], floorRPM <= fan.maximumRPM else {
                    reset(); return .system(.noData)
                }
                let span = fan.maximumRPM - fan.minimumRPM
                lower = max(lower, (floorRPM - fan.minimumRPM) / span)
                lower = max(lower, (previous - 0.04 * span * elapsed - fan.minimumRPM) / span)
                upper = min(upper, (previous + riseRPMPerSecond * elapsed - fan.minimumRPM) / span)
            }
            guard lower <= upper, lower <= 1, upper >= 0 else {
                reset(); return .system(.userChoice)
            }
            let speed = min(max(target, lower), upper)
            record(speed: speed, fans: fans, details: details, now: now)
            return .manual(speed: speed, temperature: nil)
        }
        // Manual state from a different mode or an unconfirmed transition: return first.
        guard allAuto else { reset(); return .system(.userChoice) }
        if activeSince != nil { reset(); lastTick = now }
        // Both actual and requested automatic speeds are considered at entry.
        let appleRPM = fans.map { max($0.currentRPM, $0.targetRPM ?? $0.currentRPM) }.max() ?? 0
        guard hot, fans.allSatisfy({ $0.rpm(forSpeed: target) >= appleRPM + 150 }) else {
            hotSince = nil
            return .system(.userChoice)
        }
        if hotSince == nil { hotSince = now }
        guard now.timeIntervalSince(hotSince ?? now) >= delay else {
            waitingSeconds = Int(ceil(delay - now.timeIntervalSince(hotSince ?? now)))
            return .system(.userChoice)
        }
        // Avoid taking over if the shared speed cannot preserve Apple's reference
        // without an abrupt increase on either fan. Leave those cases to macOS.
        guard fans.allSatisfy({ appleRPM <= $0.maximumRPM }),
              !details.contains(where: { $0.temperature >= $0.category.thresholds.critical - 5 }) else {
            reset(); return .system(.userChoice)
        }
        let speed = fans.map { fan in
            ((appleRPM - fan.minimumRPM) / (fan.maximumRPM - fan.minimumRPM)).clamped(to: 0...1)
        }.max() ?? 1
        guard fans.allSatisfy({ fan in
            fan.rpm(forSpeed: speed) <= max(fan.currentRPM, fan.targetRPM ?? fan.currentRPM) + 1
        }) else { reset(); return .system(.userChoice) }
        activeSince = now
        referenceRPM = appleRPM
        coolSince = nil
        record(speed: speed, fans: fans, details: details, now: now)
        return .manual(speed: speed, temperature: nil)
    }

    private mutating func record(speed: Double, fans: [FanStatus],
                                 details: [ComponentCurves.Demand], now: Date) {
        commandedRPM = Dictionary(uniqueKeysWithValues: fans.map { ($0.index, $0.rpm(forSpeed: speed)) })
        previousTemperatures = Dictionary(uniqueKeysWithValues: details.map { ($0.category, $0.temperature) })
        previousCommandDate = now
    }
}

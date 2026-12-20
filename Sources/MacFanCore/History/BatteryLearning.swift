import Foundation

/// Source keys are never mixed into one learned reference.
public enum BatteryCapacitySource: String, Codable, Hashable, Sendable {
    case appleRaw, nominal, fullCharge, legacyMax
}

public struct BatteryCapacitySample: Hashable, Sendable {
    public let source: BatteryCapacitySource
    public let design: Int
    public let capacity: Int
    public let cycles: Int

    public init?(source: BatteryCapacitySource, design: Int, capacity: Int, cycles: Int) {
        // Plausibility bounds for learning only; these are not battery safety thresholds.
        // In particular reject percentage-valued MaxCapacity and missing/zero estimates.
        guard (101...50_000).contains(design), (101...75_000).contains(capacity),
              Double(capacity) / Double(design) >= 0.1,
              Double(capacity) / Double(design) <= 1.5, (0...100_000).contains(cycles) else { return nil }
        self.source = source
        self.design = design
        self.capacity = capacity
        self.cycles = cycles
    }
}

/// One observed value per UTC hour. Three distinct hours qualify a completed day.
/// No inferred samples, charge/discharge instructions or extra sensor polling.
public struct BatteryLearningLog: Codable, Equatable, Sendable {
    public static let requiredDays = 14
    public static let comparisonDays = 7
    private static let retainedDays = 120

    private struct Hour: Codable, Equatable, Sendable {
        let hour: Int
        let capacity: Int
    }

    private struct Day: Codable, Equatable, Sendable {
        let day: Int
        var hours: [Hour]
        var median: Double? {
            guard hours.count >= 3 else { return nil }
            return BatteryLearningLog.median(hours.map { Double($0.capacity) })
        }
    }

    private struct Reference: Codable, Equatable, Sendable {
        let capacity: Double
        let lastDay: Int
    }

    public private(set) var version = 1
    private var source: BatteryCapacitySource?
    private var design: Int?
    private var lastCycles: Int?
    private var lastHour: Int?
    private var days: [Day] = []
    private var reference: Reference?

    public init() {}

    public var qualifiedDays: Int {
        if reference != nil { return Self.requiredDays }
        guard let lastHour else { return 0 }
        return min(Self.requiredDays, days.filter { $0.day < lastHour / 24 && $0.median != nil }.count)
    }
    public var progress: Int { qualifiedDays * 100 / Self.requiredDays }
    public var lastDayHours: Int { min(3, days.last?.hours.count ?? 0) }
    public var referenceCapacity: Double? { reference?.capacity }

    /// Keep a changed source, lower cycle count or different design out of the existing profile.
    /// No serial numbers are retained; this cannot identify every possible battery replacement.
    public func matches(_ sample: BatteryCapacitySample) -> Bool {
        guard let source, let design, let lastCycles else { return true }
        return source == sample.source && design == sample.design && sample.cycles >= lastCycles
    }

    @discardableResult
    public mutating func record(_ sample: BatteryCapacitySample, at date: Date) -> Bool {
        let time = date.timeIntervalSince1970
        guard time.isFinite, time >= 0, time < 100_000_000 * 3600,
              matches(sample) else { return false }
        let hour = Int(time / 3600)
        if let lastHour, hour <= lastHour { return false }
        let day = hour / 24
        source = sample.source
        design = sample.design
        lastCycles = sample.cycles
        lastHour = hour
        let reading = Hour(hour: hour, capacity: sample.capacity)
        if days.last?.day == day {
            days[days.count - 1].hours.append(reading)
        } else {
            days.append(Day(day: day, hours: [reading]))
        }
        // Never recompute a locked personal reference, even as old daily values are removed.
        if reference == nil {
            let qualified = days.filter { $0.day < day && $0.median != nil }
            if qualified.count >= Self.requiredDays {
                let initial = Array(qualified.prefix(Self.requiredDays))
                if let median = Self.median(initial.compactMap(\.median)), let end = initial.last {
                    reference = Reference(capacity: median, lastDay: end.day)
                }
            }
        }
        // Until the reference exists, retain qualified days so intermittent use does not
        // discard earlier progress. After locking, retain only the most recent 120 observed days.
        if reference == nil {
            days.removeAll { $0.day < day && $0.median == nil }
        }
        if days.count > Self.retainedDays { days.removeFirst(days.count - Self.retainedDays) }
        return true
    }

    public var recentComparisonDays: Int {
        min(Self.comparisonDays, comparisonValues.count)
    }

    public var recentCapacity: Double? {
        let values = comparisonValues
        guard values.count >= Self.comparisonDays else { return nil }
        return Self.median(Array(values.suffix(Self.comparisonDays)))
    }

    /// Signed change relative to learned initial estimate; not a direct wear measurement.
    public var capacityChange: Double? {
        guard let initial = referenceCapacity, initial > 0, let recent = recentCapacity else { return nil }
        return (recent - initial) / initial
    }

    private var comparisonValues: [Double] {
        guard let reference, let lastHour else { return [] }
        return days.filter { $0.day > reference.lastDay && $0.day < lastHour / 24 }.compactMap(\.median)
    }

    static func median(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    fileprivate var valid: Bool {
        guard version == 1, days.count <= Self.retainedDays else { return false }
        if days.isEmpty {
            return source == nil && design == nil && lastCycles == nil && lastHour == nil && reference == nil
        }
        guard let source, let design, let cycles = lastCycles, let lastHour,
              (0..<100_000_000).contains(lastHour), days.last?.hours.last?.hour == lastHour else { return false }
        var previousDay = -1
        for day in days {
            guard day.day > previousDay, day.day <= lastHour / 24,
                  (1...24).contains(day.hours.count) else { return false }
            previousDay = day.day
            var previousHour = -1
            for reading in day.hours {
                guard reading.hour > previousHour, reading.hour / 24 == day.day,
                      (0...lastHour).contains(reading.hour),
                      BatteryCapacitySample(source: source, design: design, capacity: reading.capacity, cycles: cycles) != nil
                else { return false }
                previousHour = reading.hour
            }
        }
        if let reference {
            guard reference.capacity.isFinite, reference.capacity >= 101, reference.capacity <= 75_000,
                  reference.capacity / Double(design) >= 0.1, reference.capacity / Double(design) <= 1.5,
                  reference.lastDay >= 0, reference.lastDay < lastHour / 24 else { return false }
        } else {
            guard qualifiedDays < Self.requiredDays else { return false }
        }
        return true
    }
}

public struct BatteryLearningFile: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> BatteryLearningLog {
        let bytes: Data
        do { bytes = try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return BatteryLearningLog() }
        guard bytes.count <= 1_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        let result = try JSONDecoder().decode(BatteryLearningLog.self, from: bytes)
        guard result.valid else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    public func save(_ log: BatteryLearningLog) throws {
        guard log.valid else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(log).write(to: url, options: .atomic)
    }
}

import Foundation

public enum InternalBatteryPresence: Sendable, Equatable {
    case unknown, present, absent
}

/// Everything MacFan knows about the hardware at one moment.
public struct HardwareSnapshot: Sendable {
    public var date: Date
    public var readings: [SensorReading]
    public var fans: [FanStatus]
    /// nil means the firmware did not provide a valid fan count, not zero fans.
    public var reportedFanCount: Int?
    public var isConfirmedFanless: Bool { reportedFanCount == 0 && fans.isEmpty }
    public var hasIncompleteFanReadings: Bool {
        guard let reportedFanCount else { return true }
        return reportedFanCount != fans.count
    }
    public var hasIdentifiedSafetyReadings: Bool {
        readings.contains { $0.sensor.isIdentified && $0.sensor.category.isSafetyRelevant && $0.celsius.isFinite }
    }
    public var battery: BatteryInfo?
    public var batteryPresence: InternalBatteryPresence
    /// Whole-system power draw in watts, where the SMC reports it (Apple Silicon).
    public var systemPower: Double?

    public init(date: Date, readings: [SensorReading], fans: [FanStatus], battery: BatteryInfo?, systemPower: Double? = nil, reportedFanCount: Int? = nil, batteryPresence: InternalBatteryPresence = .unknown) {
        self.date = date
        self.readings = readings
        self.fans = fans
        self.reportedFanCount = reportedFanCount
        self.battery = battery
        self.batteryPresence = battery != nil ? .present : batteryPresence
        self.systemPower = systemPower
    }

    public static let empty = HardwareSnapshot(date: .distantPast, readings: [], fans: [], battery: nil)

    public func reading(id: String) -> SensorReading? {
        readings.first { $0.id == id }
    }

    /// Hottest identified reading, optionally restricted to some categories.
    public func hottest(in categories: Set<SensorCategory>? = nil) -> SensorReading? {
        readings
            .filter { $0.sensor.isIdentified && (categories?.contains($0.sensor.category) ?? true) }
            .max { $0.celsius < $1.celsius }
    }

    /// One summary per category, in display order.
    public func summaries(includeUnidentified: Bool = false) -> [CategorySummary] {
        let visible = readings.filter { includeUnidentified || $0.sensor.isIdentified }
        return Dictionary(grouping: visible, by: \.sensor.category)
            .compactMap { CategorySummary(category: $0.key, readings: $0.value) }
            .sorted { $0.category < $1.category }
    }

    /// The most concerning level across safety-relevant sensors.
    public var worstLevel: TemperatureLevel {
        readings
            .filter { $0.sensor.isIdentified && $0.sensor.category.isSafetyRelevant }
            .map(\.level)
            .max() ?? .cool
    }
}

public struct CategorySummary: Identifiable, Hashable, Sendable {
    public let category: SensorCategory
    public let hottest: SensorReading
    public let average: Double
    public let count: Int

    public init?(category: SensorCategory, readings: [SensorReading]) {
        guard let hottest = readings.max(by: { $0.celsius < $1.celsius }) else { return nil }
        self.category = category
        self.hottest = hottest
        self.average = readings.map(\.celsius).reduce(0, +) / Double(readings.count)
        self.count = readings.count
    }

    public var id: SensorCategory { category }
    public var level: TemperatureLevel { hottest.level }
}

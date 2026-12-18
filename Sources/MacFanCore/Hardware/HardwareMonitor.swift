import Foundation
import IOKit
import SMCKit

/// Reads sensors, fans and battery. Everything here is read-only and needs no privileges.
///
/// An actor rather than main-actor code because sensor discovery enumerates thousands of
/// SMC keys (~0.5 s), which would hang the UI, and because it owns non-`Sendable`
/// providers that must only ever be touched from one place.
public actor HardwareMonitor {
    /// Health changes slowly, but charge rate and time left are live numbers. A full
    /// IORegistry read takes about 0.3 ms on an M1 Pro, so every few seconds costs nothing.

    /// Total system power. Apple Silicon and some Intel Macs publish it; others don't have the key.
    private static let systemPowerKey: SMCKey = "PSTR"

    private let smc: SMCConnection?
    private let sensorProvider: CompositeSensorProvider
    private let fanControl: SMCFanControl<SMCConnection>?
    private var sensors: [Sensor]?
    private var battery: (date: Date, info: BatteryInfo?)?
    private var batteryPresence: InternalBatteryPresence = .unknown

    public init() {
        let smc = try? SMCConnection()
        self.smc = smc
        sensorProvider = CompositeSensorProvider(smc: smc)
        fanControl = smc.map { SMCFanControl(smc: $0) }
    }

    /// `false` in virtual machines and other environments without an SMC.
    public var hasSMC: Bool { fanControl != nil }

    public func snapshot(at date: Date = Date(), batteryRefreshInterval: TimeInterval = 5) -> HardwareSnapshot {
        let sensors = self.sensors ?? discover()
        let fanCount = try? fanControl?.fanCount()
        let battery = readBattery(at: date, interval: batteryRefreshInterval)
        return HardwareSnapshot(
            date: date,
            readings: sensorProvider.read(sensors),
            fans: readFans(count: fanCount),
            battery: battery,
            systemPower: readSystemPower(),
            reportedFanCount: fanCount,
            batteryPresence: batteryPresence
        )
    }

    /// Forgets known sensors and searches again, e.g. after an external drive is attached.
    @discardableResult
    public func discover() -> [Sensor] {
        let found = sensorProvider.discover()
        sensors = found
        return found
    }

    private func readFans(count: Int?) -> [FanStatus] {
        guard let count, let fanControl else { return [] }
        let readings = (0..<count).compactMap { fanControl.reading(fan: $0) }
        return readings.map { reading in
            // Unknown limits are shown as best-effort numbers but flagged, so MacFan never
            // takes manual control of a fan whose safe range it doesn't know.
            let limits = reading.validLimits
            return FanStatus(
                index: reading.index,
                name: FanStatus.name(forIndex: reading.index, count: count),
                currentRPM: reading.actualRPM,
                minimumRPM: limits?.lowerBound ?? 0,
                maximumRPM: limits?.upperBound ?? reading.actualRPM,
                targetRPM: reading.targetRPM,
                isManual: reading.isManual,
                hasKnownLimits: limits != nil
            )
        }
    }

    /// Re-reads the battery on the next snapshot, e.g. right after the power source changed.
    public func invalidateBattery() {
        battery = nil
    }

    private func readSystemPower() -> Double? {
        guard let watts = smc?.double(Self.systemPowerKey), watts.isFinite, watts > 0, watts < 1000 else { return nil }
        return watts
    }

    private func readBattery(at date: Date, interval: TimeInterval) -> BatteryInfo? {
        let interval = interval.isFinite ? min(max(interval, 5), 30) : 5
        let cacheInterval = batteryPresence == .absent ? 300 : interval
        if let battery, (0..<cacheInterval).contains(date.timeIntervalSince(battery.date)) {
            return battery.info
        }
        let result = BatteryReader.readWithPresence()
        // A previously seen internal battery is not reclassified as absent by a transient lookup failure.
        if result.presence == .present || batteryPresence != .present { batteryPresence = result.presence }
        let info = result.info
        battery = (date, info)
        return info
    }
}

public enum BatteryReader {
    /// `nil` on Macs without a battery.
    public static func read() -> BatteryInfo? {
        readWithPresence().info
    }

    public static func readWithPresence(model: String? = HardwareControlPolicy.currentModel) -> (presence: InternalBatteryPresence, info: BatteryInfo?) {
        // This exact desktop model has no internal rechargeable battery.
        // Do not infer the same from missing telemetry on unknown or portable Macs.
        if model == "iMacPro1,1" { return (.absent, nil) }
        var iterator: io_iterator_t = IO_OBJECT_NULL
        guard let matching = IOServiceMatching("AppleSmartBattery"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS,
              iterator != IO_OBJECT_NULL else { return (.unknown, nil) }
        defer { IOObjectRelease(iterator) }
        let service = IOIteratorNext(iterator)
        guard service != IO_OBJECT_NULL else { return (IOIteratorIsValid(iterator) != 0 ? .absent : .unknown, nil) }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = properties?.takeRetainedValue() as? [String: Any]
        else { return (.present, nil) }
        if let installed = dictionary["BatteryInstalled"] as? Bool, !installed { return (.absent, nil) }
        return (.present, BatteryInfo(properties: dictionary))
    }
}

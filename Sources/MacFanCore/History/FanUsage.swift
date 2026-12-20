import Foundation

/// Local, observed use only. No lifetime counters, health scores or hardware writes.
public struct FanUsage: Codable, Equatable, Sendable {
    public fileprivate(set) var runningSeconds: Double = 0
    public fileprivate(set) var stoppedSeconds: Double = 0
    public fileprivate(set) var lowSeconds: Double = 0
    public fileprivate(set) var mediumSeconds: Double = 0
    public fileprivate(set) var highSeconds: Double = 0
    public fileprivate(set) var unclassifiedSeconds: Double = 0
    public fileprivate(set) var rpmSeconds: Double = 0
    public fileprivate(set) var peakRPM: Double = 0

    public var averageRunningRPM: Double? {
        runningSeconds > 0 ? rpmSeconds / runningSeconds : nil
    }

    fileprivate var valid: Bool {
        let times = [runningSeconds, stoppedSeconds, lowSeconds, mediumSeconds, highSeconds, unclassifiedSeconds]
        return times.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1e10 } &&
            abs(lowSeconds + mediumSeconds + highSeconds + unclassifiedSeconds - runningSeconds) <= 0.1 &&
            rpmSeconds.isFinite && rpmSeconds >= 0 && rpmSeconds <= runningSeconds * 100_000 &&
            peakRPM.isFinite && peakRPM >= 0 && peakRPM < 100_000
    }

    fileprivate mutating func record(_ first: FanStatus, _ second: FanStatus, seconds: Double) {
        if first.currentRPM == 0 && second.currentRPM == 0 {
            stoppedSeconds += seconds
        } else if first.currentRPM > 0 && second.currentRPM > 0 {
            runningSeconds += seconds
            rpmSeconds += (first.currentRPM + second.currentRPM) / 2 * seconds
            peakRPM = max(peakRPM, max(first.currentRPM, second.currentRPM))
            // Do not guess the band when limits are unknown or an interval crosses bands.
            if let a = Self.band(first), let b = Self.band(second), a == b {
                switch a {
                case 0: lowSeconds += seconds
                case 1: mediumSeconds += seconds
                default: highSeconds += seconds
                }
            } else {
                unclassifiedSeconds += seconds
            }
        }
        // Starting/stopping intervals are intentionally not counted.
    }

    private static func band(_ fan: FanStatus) -> Int? {
        guard fan.hasKnownLimits, fan.maximumRPM.isFinite, fan.maximumRPM > 0,
              fan.maximumRPM < 100_000, fan.minimumRPM.isFinite,
              fan.minimumRPM >= 0, fan.minimumRPM <= fan.maximumRPM,
              fan.currentRPM <= fan.maximumRPM else { return nil }
        let fraction = fan.currentRPM / fan.maximumRPM
        return fraction < 0.4 ? 0 : fraction < 0.7 ? 1 : 2
    }
}

public struct FanUsageData: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public private(set) var version = FanUsageData.currentVersion
    public fileprivate(set) var fans: [Int: FanUsage] = [:]
    public init() {}

    fileprivate var valid: Bool {
        version == Self.currentVersion && fans.count <= 10 &&
            fans.allSatisfy { (0..<10).contains($0.key) && $0.value.valid }
    }
}

/// Integrates only adjacent, complete snapshots no more than 20 seconds apart.
/// The previous snapshot is deliberately never persisted between app launches.
public struct FanUsageRecorder: Sendable {
    public private(set) var data: FanUsageData
    private var previous: HardwareSnapshot?
    public init(data: FanUsageData = FanUsageData()) { self.data = data }

    public mutating func breakSequence() { previous = nil }

    @discardableResult
    public mutating func record(_ snapshot: HardwareSnapshot) -> Bool {
        guard let count = snapshot.reportedFanCount, (1...10).contains(count),
              count == snapshot.fans.count, snapshot.date.timeIntervalSinceReferenceDate.isFinite,
              Set(snapshot.fans.map(\.index)) == Set(0..<count),
              snapshot.fans.allSatisfy({ $0.currentRPM.isFinite && $0.currentRPM >= 0 && $0.currentRPM < 100_000 })
        else { breakSequence(); return false }
        let last = previous
        previous = snapshot
        guard let last, last.reportedFanCount == count else { return false }
        let elapsed = snapshot.date.timeIntervalSince(last.date)
        guard elapsed > 0, elapsed <= 20 else { return false }
        var changed = false
        for fan in snapshot.fans {
            guard let old = last.fans.first(where: { $0.index == fan.index }) else { continue }
            var usage = data.fans[fan.index] ?? FanUsage()
            let before = usage
            usage.record(old, fan, seconds: elapsed)
            if usage != before && usage.valid {
                data.fans[fan.index] = usage
                changed = true
            }
        }
        return changed
    }
}

/// Unknown or damaged data is never silently replaced.
public struct FanUsageFile: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> FanUsageData {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return FanUsageData()
        }
        let result = try JSONDecoder().decode(FanUsageData.self, from: bytes)
        guard result.valid else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    public func save(_ data: FanUsageData) throws {
        guard data.valid else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
    }
}

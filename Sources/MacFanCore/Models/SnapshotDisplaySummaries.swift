/// Lazy, presentation-only cache for exactly one hardware snapshot.
/// Replacing this value when a new snapshot arrives invalidates both display policies.
/// No sensor polling, threshold evaluation or fan control depends on this cache.
public struct SnapshotDisplaySummaries: Sendable {
    private let snapshot: HardwareSnapshot
    private var identified: [CategorySummary]?
    private var all: [CategorySummary]?

    public init(snapshot: HardwareSnapshot) {
        self.snapshot = snapshot
    }

    public mutating func summaries(includeUnidentified: Bool) -> [CategorySummary] {
        if let cached = includeUnidentified ? all : identified { return cached }
        let result = snapshot.summaries(includeUnidentified: includeUnidentified)
            .filter { $0.category != .battery || snapshot.batteryPresence != .absent }
        if includeUnidentified {
            all = result
        } else {
            identified = result
        }
        return result
    }
}

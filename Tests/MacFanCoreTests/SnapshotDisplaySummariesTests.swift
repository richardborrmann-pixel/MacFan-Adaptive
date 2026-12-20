import Foundation
import Testing
@testable import MacFanCore

@Suite("Snapshot display summary cache")
struct SnapshotDisplaySummariesTests {
    @Test func displayPoliciesRemainIndependent() {
        let snapshot = Fixtures.snapshot([
            Fixtures.reading(40, id: "cpu"),
            Fixtures.reading(70, category: .cpu, id: "unknown", identified: false),
            Fixtures.reading(35, category: .storage, id: "ssd")
        ])
        var cache = SnapshotDisplaySummaries(snapshot: snapshot)
        let identified = cache.summaries(includeUnidentified: false)
        let all = cache.summaries(includeUnidentified: true)
        #expect(identified == snapshot.summaries(includeUnidentified: false))
        #expect(all == snapshot.summaries(includeUnidentified: true))
        #expect(identified.first?.hottest.celsius == 40)
        #expect(all.first?.hottest.celsius == 70)
        #expect(cache.summaries(includeUnidentified: false) == identified)
        #expect(cache.summaries(includeUnidentified: true) == all)
    }

    @Test func newSnapshotReplacesBothPoliciesEvenWithSameTimestamp() {
        let initial = Fixtures.snapshot([Fixtures.reading(40, id: "cpu")])
        var next = initial
        next.readings = [Fixtures.reading(80, id: "cpu")]
        var cache = SnapshotDisplaySummaries(snapshot: initial)
        _ = cache.summaries(includeUnidentified: false)
        _ = cache.summaries(includeUnidentified: true)
        cache = SnapshotDisplaySummaries(snapshot: next)
        #expect(cache.summaries(includeUnidentified: false).first?.hottest.celsius == 80)
        #expect(cache.summaries(includeUnidentified: true).first?.hottest.celsius == 80)
    }

    @Test func batteryVisibilityAndEmptySnapshots() {
        var snapshot = Fixtures.snapshot([
            Fixtures.reading(40, id: "cpu"),
            Fixtures.reading(30, category: .battery, id: "battery")
        ])
        snapshot.batteryPresence = .absent
        var cache = SnapshotDisplaySummaries(snapshot: snapshot)
        #expect(cache.summaries(includeUnidentified: false).map(\.category) == [.cpu])
        #expect(cache.summaries(includeUnidentified: true).map(\.category) == [.cpu])
        snapshot.batteryPresence = .unknown
        cache = SnapshotDisplaySummaries(snapshot: snapshot)
        #expect(cache.summaries(includeUnidentified: false).map(\.category) == [.cpu, .battery])
        cache = SnapshotDisplaySummaries(snapshot: .empty)
        #expect(cache.summaries(includeUnidentified: false).isEmpty)
        #expect(cache.summaries(includeUnidentified: true).isEmpty)
    }
}

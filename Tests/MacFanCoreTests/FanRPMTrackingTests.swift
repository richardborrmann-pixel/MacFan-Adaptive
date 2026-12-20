import Foundation
import Testing
@testable import MacFanCore

@Suite("Passive fan RPM tracking")
struct FanRPMTrackingTests {
    private func fan(_ actual: Double, _ target: Double? = 2500, manual: Bool = false) -> FanStatus {
        FanStatus(index: 0, name: "Fan", currentRPM: actual, minimumRPM: 1000,
                  maximumRPM: 8000, targetRPM: target, isManual: manual)
    }

    private func date(_ seconds: Double) -> Date {
        Date(timeIntervalSinceReferenceDate: 1000 + seconds)
    }

    @Test func signedDeviation() throws {
        let d = try #require(FanRPMDeviation(fan: fan(2499)))
        #expect(d.rpm == -1)
        #expect(abs(d.fraction + 0.0004) < 0.000001)
        #expect(FanRPMDeviation(fan: fan(2501))?.rpm == 1)
    }

    @Test func rejectsInvalidMeasurements() {
        for target in [nil, 0, -1, .nan, .infinity, 100000] as [Double?] {
            #expect(FanRPMDeviation(fan: fan(2500, target)) == nil)
        }
        for actual in [Double.nan, .infinity, -1, 100000] {
            #expect(FanRPMDeviation(fan: fan(actual)) == nil)
        }
    }

    private func readyTracking() -> FanRPMTracking {
        var tracking = FanRPMTracking()
        for i in [0.0, 5, 10, 15, 20] { tracking.record(fan(2500), at: date(i)) }
        return tracking
    }

    @Test func reportsSpanOnlyWithEnoughData() {
        var tracking = FanRPMTracking()
        tracking.record(fan(2498), at: date(0))
        tracking.record(fan(2502), at: date(5))
        #expect(tracking.isSettling)
        tracking.record(fan(2500), at: date(10))
        #expect(!tracking.isSettling)
        #expect(tracking.observedSpanRPM == nil)
        tracking.record(fan(2498), at: date(15))
        #expect(tracking.observedSpanRPM == nil)
        tracking.record(fan(2502), at: date(20))
        #expect(tracking.observedSpanRPM == 4)
    }

    @Test func resetsOnChangesAndGaps() {
        for reset in [fan(3000, 3000), fan(2500, nil), fan(2500, 2500, manual: true)] {
            var tracking = readyTracking()
            #expect(tracking.observedSpanRPM == 0)
            tracking.record(reset, at: date(25))
            #expect(tracking.observedSpanRPM == nil)
        }
        var tracking = readyTracking()
        tracking.record(fan(2500), at: date(41))
        #expect(tracking.observedSpanRPM == nil)
        #expect(tracking.isSettling)
    }

    @Test func rejectsSlowTargetDrift() {
        var tracking = readyTracking()
        tracking.record(fan(2508, 2508), at: date(25))
        tracking.record(fan(2516, 2516), at: date(30))
        #expect(tracking.observedSpanRPM == nil)
        #expect(tracking.isSettling)
    }

    @Test func excludesStartupFromConstantTargetWindow() {
        var tracking = FanRPMTracking()
        for (t, rpm) in [(0.0, 0.0), (5, 800), (10, 1600), (15, 2200), (20, 2500), (25, 2500)] {
            tracking.record(fan(rpm), at: date(t))
            #expect(tracking.observedSpanRPM == nil)
        }
        tracking.record(fan(2500), at: date(30))
        #expect(!tracking.isSettling)
        tracking.record(fan(2498), at: date(35))
        tracking.record(fan(2502), at: date(40))
        #expect(tracking.observedSpanRPM == 4)
    }

    @Test func prolongedStartupDoesNotQualifyByTimeAlone() {
        var tracking = FanRPMTracking()
        for t in stride(from: 0.0, through: 60, by: 5) { tracking.record(fan(1200), at: date(t)) }
        #expect(tracking.isSettling)
        #expect(tracking.observedSpanRPM == nil)
        #expect(FanRPMDeviation(fan: fan(1200))?.rpm == -1300)
    }

    @Test func qualificationNeedsThreeReadingsAndUninterruptedNearTarget() {
        var tracking = FanRPMTracking()
        tracking.record(fan(2500), at: date(0))
        tracking.record(fan(2500), at: date(10))
        #expect(tracking.isSettling)
        tracking.record(fan(2000), at: date(15))
        tracking.record(fan(2500), at: date(20))
        tracking.record(fan(2500), at: date(25))
        #expect(tracking.isSettling)
        tracking.record(fan(2500), at: date(30))
        #expect(!tracking.isSettling)
        #expect(tracking.observedSpanRPM == nil)
    }

    @Test func realDeviationsRemainInQualifiedWindow() {
        var tracking = readyTracking()
        tracking.record(fan(2100), at: date(25))
        #expect(tracking.observedSpanRPM == 400)
        #expect(!tracking.isSettling)
        tracking.record(fan(0), at: date(30))
        #expect(tracking.observedSpanRPM == nil)
        #expect(FanRPMDeviation(fan: fan(0))?.rpm == -2500)
        tracking.record(fan(2500), at: date(35))
        #expect(tracking.isSettling)
        #expect(tracking.observedSpanRPM == nil)
    }

    @Test func zeroTargetAndInvalidDatesRestartQualification() {
        var tracking = readyTracking()
        tracking.record(fan(2500, 0), at: date(25))
        #expect(tracking.observedSpanRPM == nil)
        tracking.record(fan(2500), at: date(30))
        tracking.record(fan(2500), at: date(35))
        tracking.record(fan(2500), at: date(34))
        tracking.record(fan(2500), at: date(40))
        #expect(tracking.isSettling)
        #expect(tracking.observedSpanRPM == nil)
    }

    @Test func sleepAndStaleSnapshotsClearOnlyComparisonWindow() {
        var history = HistoryStore()
        func snapshot(_ seconds: Double) -> HardwareSnapshot {
            HardwareSnapshot(date: date(seconds), readings: [], fans: [fan(2500)],
                             battery: nil, reportedFanCount: 1)
        }
        for t in [0.0, 5, 10, 15, 20] { history.record(snapshot(t)) }
        #expect(history.fanObservedSpanRPM(index: 0) == 0)
        history.resetFanRPMTracking()
        history.record(snapshot(21), trackFanRPM: false)
        #expect(history.fanObservedSpanRPM(index: 0) == nil)
        #expect(!history.fanRPMIsSettling(index: 0))
        #expect(history.values(for: HistoryStore.key(forFan: 0)).count == 6)
        history.record(snapshot(25))
        #expect(history.fanRPMIsSettling(index: 0))
    }

    @Test func oldSamplesExpireAndMissingFansReset() {
        var history = HistoryStore()
        func snapshot(_ seconds: Double, _ actual: Double) -> HardwareSnapshot {
            HardwareSnapshot(date: date(seconds), readings: [], fans: [fan(actual)],
                             battery: nil, reportedFanCount: 1)
        }
        for seconds in [0.0, 5, 10, 15, 20] { history.record(snapshot(seconds, 2500)) }
        history.record(snapshot(25, 2400))
        #expect(history.fanObservedSpanRPM(index: 0) == 100)
        for seconds in stride(from: 30.0, through: 90, by: 5) {
            history.record(snapshot(seconds, 2500))
        }
        #expect(history.fanObservedSpanRPM(index: 0) == 0)
        history.record(HardwareSnapshot(date: date(95), readings: [], fans: [],
                                        battery: nil, reportedFanCount: 1))
        #expect(history.fanObservedSpanRPM(index: 0) == nil)
    }
}

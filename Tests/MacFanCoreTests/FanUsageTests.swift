import Foundation
import Testing
@testable import MacFanCore

@Suite("Local fan use")
struct FanUsageTests {
    private func snapshot(_ seconds: Double, _ rpm: Double, count: Int? = 1,
                          limits: Bool = true, index: Int = 0) -> HardwareSnapshot {
        HardwareSnapshot(date: Date(timeIntervalSinceReferenceDate: 1000 + seconds), readings: [],
                         fans: [FanStatus(index: index, name: "Fan", currentRPM: rpm, minimumRPM: 1000,
                                          maximumRPM: 8000, targetRPM: nil, isManual: false, hasKnownLimits: limits)],
                         battery: nil, reportedFanCount: count)
    }

    @Test func runningStoppedAndTransitions() throws {
        var recorder = FanUsageRecorder()
        for (t, rpm) in [(0.0, 2000.0), (10, 3000), (20, 0), (30, 0), (40, 4000), (50, 4000), (60, 6000), (70, 6000)] {
            recorder.record(snapshot(t, rpm))
        }
        let usage = try #require(recorder.data.fans[0])
        #expect(usage.runningSeconds == 40)
        #expect(usage.stoppedSeconds == 10)
        #expect(usage.lowSeconds == 10)
        #expect(usage.mediumSeconds == 10)
        #expect(usage.highSeconds == 10)
        #expect(usage.unclassifiedSeconds == 10)
        #expect(usage.averageRunningRPM == 4375)
        #expect(usage.peakRPM == 6000)
    }

    @Test func excludesGapsAndSleep() throws {
        var recorder = FanUsageRecorder()
        recorder.record(snapshot(0, 2000))
        recorder.record(snapshot(21, 2000))
        recorder.record(snapshot(25, 2000))
        recorder.breakSequence()
        recorder.record(snapshot(26, 2000))
        recorder.record(snapshot(30, 2000))
        let usage = try #require(recorder.data.fans[0])
        #expect(usage.runningSeconds == 8)
    }

    @Test func rejectsInvalidAndPartialReadings() {
        for invalid in [snapshot(5, .nan), snapshot(5, -1), snapshot(5, 2000, count: nil),
                        snapshot(5, 2000, count: 2), snapshot(5, 2000, index: 1)] {
            var recorder = FanUsageRecorder()
            recorder.record(snapshot(0, 2000))
            recorder.record(invalid)
            recorder.record(snapshot(10, 2000))
            #expect(recorder.data.fans.isEmpty)
        }
    }

    @Test func unknownLimitsDoNotInventBand() throws {
        var recorder = FanUsageRecorder()
        recorder.record(snapshot(0, 2500, limits: false))
        recorder.record(snapshot(10, 2500, limits: false))
        let usage = try #require(recorder.data.fans[0])
        #expect(usage.runningSeconds == 10)
        #expect(usage.unclassifiedSeconds == 10)
        #expect(usage.lowSeconds == 0)
    }

    @Test func persistenceAndNoCrossLaunchGap() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = FanUsageFile(url: directory.appendingPathComponent("fan-usage.json"))
        #expect(try file.load() == FanUsageData())
        var recorder = FanUsageRecorder()
        recorder.record(snapshot(0, 2000))
        recorder.record(snapshot(10, 2000))
        try file.save(recorder.data)
        let loaded = try file.load()
        #expect(loaded == recorder.data)
        var restarted = FanUsageRecorder(data: loaded)
        let changed = restarted.record(snapshot(15, 2000))
        #expect(!changed)
        #expect(restarted.data == loaded)
    }

    @Test func rejectsFutureAndDamagedFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = FanUsageFile(url: directory.appendingPathComponent("fan-usage.json"))
        for raw in ["{\"version\":2,\"fans\":{}}", "not JSON"] {
            let bytes = Data(raw.utf8)
            try bytes.write(to: file.url)
            #expect(throws: (any Error).self) { try file.load() }
            #expect(try Data(contentsOf: file.url) == bytes)
        }
    }
}

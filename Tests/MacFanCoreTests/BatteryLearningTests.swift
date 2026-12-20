import Foundation
import Testing
@testable import MacFanCore

@Suite("Passive battery learning")
struct BatteryLearningTests {
    private func time(_ day: Int, _ hour: Int = 0) -> Date {
        Date(timeIntervalSince1970: Double(20_000 * 24 + day * 24 + hour) * 3600)
    }

    private func sample(_ capacity: Int = 5000, cycles: Int = 10,
                        source: BatteryCapacitySource = .appleRaw) throws -> BatteryCapacitySample {
        try #require(BatteryCapacitySample(source: source, design: 5000, capacity: capacity, cycles: cycles))
    }

    @Test func requiresRealCapacityAndCycles() throws {
        let missing = try #require(BatteryInfo(properties: ["DesignCapacity": 5000, "MaxCapacity": 100, "CycleCount": 4]))
        #expect(missing.learningCapacity == nil)
        let fallback = try #require(BatteryInfo(properties: ["DesignCapacity": 5000, "CycleCount": 4]))
        #expect(fallback.learningCapacity == nil)
        let noCycle = try #require(BatteryInfo(properties: ["DesignCapacity": 5000, "AppleRawMaxCapacity": 4900]))
        #expect(noCycle.learningCapacity == nil)
        let actual = try #require(BatteryInfo(properties: ["DesignCapacity": 5000, "AppleRawMaxCapacity": 4900, "CycleCount": 0]))
        #expect(actual.learningCapacity?.capacity == 4900)
        #expect(actual.learningCapacity?.cycles == 0)
    }

    @Test func doesNotCountDuplicateHoursOrPartialDay() throws {
        var log = BatteryLearningLog()
        let reading = try sample()
        for hour in [0, 0, 1, 1] { log.record(reading, at: time(0, hour)) }
        log.record(reading, at: time(1))
        #expect(log.qualifiedDays == 0)
        #expect(log.progress == 0)
        log.record(reading, at: time(1, 1))
        log.record(reading, at: time(1, 2))
        #expect(log.qualifiedDays == 0)
        log.record(reading, at: time(2))
        #expect(log.qualifiedDays == 1)
    }

    @Test func referenceLocksAndNeedsIndependentComparisonDays() throws {
        var log = BatteryLearningLog()
        let initial = try sample()
        let lower = try sample(4800, cycles: 12)
        for day in 0..<14 {
            for hour in [0, 4, 8] { log.record(initial, at: time(day, hour)) }
        }
        #expect(log.progress < 100)
        #expect(log.referenceCapacity == nil)
        for day in 14..<21 {
            for hour in [0, 4, 8] { log.record(lower, at: time(day, hour)) }
        }
        #expect(log.progress == 100)
        #expect(log.referenceCapacity == 5000)
        #expect(log.recentCapacity == nil)
        log.record(lower, at: time(21))
        let change = try #require(log.capacityChange)
        #expect(abs(change + 0.04) < 0.000001)
        #expect(log.referenceCapacity == 5000)
        #expect(log.recentCapacity == 4800)
    }

    @Test func rejectsChangedSourceAndCycleRollback() throws {
        var log = BatteryLearningLog()
        log.record(try sample(), at: time(0))
        let previous = log
        let lowerCycle = try sample(cycles: 9)
        let otherSource = try sample(source: .nominal)
        #expect(!log.matches(lowerCycle))
        #expect(!log.matches(otherSource))
        log.record(lowerCycle, at: time(1))
        log.record(otherSource, at: time(2))
        #expect(log == previous)
    }

    @Test func sparseDaysDoNotCreateProgress() throws {
        var log = BatteryLearningLog()
        let reading = try sample()
        for day in 0..<200 { log.record(reading, at: time(day)) }
        #expect(log.progress == 0)
        #expect(log.capacityChange == nil)
    }

    @Test func persistenceRejectsUnknownVersionWithoutOverwriting() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = BatteryLearningFile(url: directory.appendingPathComponent("battery-learning.json"))
        #expect(try file.load() == BatteryLearningLog())
        var log = BatteryLearningLog()
        let reading = try sample()
        log.record(reading, at: time(0))
        try file.save(log)
        #expect(try file.load() == log)
        let invalid = Data("{\"version\":2,\"days\":[]}".utf8)
        try invalid.write(to: file.url)
        #expect(throws: (any Error).self) { try file.load() }
        #expect(try Data(contentsOf: file.url) == invalid)
    }

    @Test func markerGeometrySupportsDifferentArtwork() {
        let markers = [0.095, 0.27, 0.45, 0.65, 0.88]
        for index in 0..<5 {
            #expect(abs(SelvaProgressScale.position(for: index * 25, markers: markers) - markers[index]) < 0.000001)
        }
        #expect(SelvaProgressScale.position(for: 50, markers: []) == SelvaProgressScale.markers[2])
    }
}

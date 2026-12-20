import Foundation
import Testing
@testable import MacFanCore

@MainActor
private final class MaintenanceCommander: FanCommanding {
    var isReady = true
    var failRestore = false
    var pauseTarget = false
    var log: [String] = []
    var targetGate: CheckedContinuation<Void, Never>?

    enum Failure: Error {
        case restoreFailed
    }

    func setTarget(rpm: Double, fanIndex: Int) async throws {
        log.append("target")

        if pauseTarget {
            await withCheckedContinuation { continuation in
                targetGate = continuation
            }
        }
    }

    func restoreSystemControl() async throws {
        log.append("restore")

        if failRestore {
            throw Failure.restoreFailed
        }
    }

    func restoreSystemControlBlocking() {
        log.append("blockingRestore")
    }

    func releaseTarget() {
        let pending = targetGate
        targetGate = nil
        pauseTarget = false
        pending?.resume()
    }
}

@Suite
@MainActor
struct HelperMaintenanceTests {
    private func manualSettings() -> CoolingSettings {
        var settings = CoolingSettings()
        settings.mode = .max
        return settings
    }

    private func snapshot() -> HardwareSnapshot {
        Fixtures.snapshot(
            [Fixtures.reading(60)],
            fans: [
                Fixtures.fan(index: 0),
                Fixtures.fan(index: 1)
            ]
        )
    }

    @Test func confirmedHandbackRequired() async {
        let commander = MaintenanceCommander()
        let engine = FanControlEngine(commander: commander)

        let began = await engine.beginHelperMaintenance()

        #expect(began)
        #expect(engine.helperMaintenanceActive)
        #expect(commander.log == ["restore"])

        engine.endHelperMaintenance()
    }

    @Test func manualTargetsBlockedDuringMaintenance() async {
        let commander = MaintenanceCommander()
        let engine = FanControlEngine(commander: commander)

        let began = await engine.beginHelperMaintenance()
        #expect(began)

        await engine.update(
            settings: manualSettings(),
            snapshot: snapshot()
        )

        #expect(!commander.log.contains("target"))
        engine.endHelperMaintenance()
    }

    @Test func concurrentMaintenanceRejected() async {
        let commander = MaintenanceCommander()
        let engine = FanControlEngine(commander: commander)

        let first = await engine.beginHelperMaintenance()
        let second = await engine.beginHelperMaintenance()

        #expect(first)
        #expect(!second)
        #expect(engine.helperMaintenanceActive)
        #expect(commander.log == ["restore"])

        engine.endHelperMaintenance()
    }

    @Test func failedHandbackRejectsMaintenance() async {
        let commander = MaintenanceCommander()
        commander.failRestore = true

        let engine = FanControlEngine(commander: commander)
        let began = await engine.beginHelperMaintenance()

        #expect(!began)
        #expect(!engine.helperMaintenanceActive)

        if case .failed = engine.state {
        } else {
            Issue.record("Expected failed handback state")
        }
    }

    @Test func unavailableHelperRejectsMaintenance() async {
        let commander = MaintenanceCommander()
        commander.isReady = false

        let engine = FanControlEngine(commander: commander)
        let began = await engine.beginHelperMaintenance()

        #expect(!began)
        #expect(!engine.helperMaintenanceActive)
        #expect(commander.log.isEmpty)
    }

    @Test func sleepAndWakeDoNotReleaseMaintenance() async {
        let commander = MaintenanceCommander()
        let engine = FanControlEngine(commander: commander)

        let began = await engine.beginHelperMaintenance()
        #expect(began)

        await engine.suspend()
        engine.resume()

        #expect(engine.helperMaintenanceActive)

        await engine.update(
            settings: manualSettings(),
            snapshot: snapshot()
        )

        #expect(!commander.log.contains("target"))
        engine.endHelperMaintenance()
    }

    @Test func maintenanceEndRestartsProtection() async {
        let commander = MaintenanceCommander()
        let engine = FanControlEngine(
            commander: commander,
            startProtection: 30,
            uptime: { 1000 }
        )

        let began = await engine.beginHelperMaintenance()
        #expect(began)

        engine.endHelperMaintenance()

        #expect(!engine.helperMaintenanceActive)
        #expect(engine.startProtectionRemaining == 30)
    }

    @Test func waitsForInFlightTarget() async {
        let commander = MaintenanceCommander()
        commander.pauseTarget = true

        let engine = FanControlEngine(commander: commander)

        let updating = Task {
            await engine.update(
                settings: manualSettings(),
                snapshot: snapshot()
            )
        }

        for _ in 0..<100 {
            if commander.targetGate != nil { break }
            try? await Task.sleep(for: .milliseconds(10))
        }

        guard commander.targetGate != nil else {
            commander.releaseTarget()
            await updating.value
            Issue.record("Target command was not reached")
            return
        }

        let maintenance = Task {
            await engine.beginHelperMaintenance()
        }

        for _ in 0..<100 {
            if engine.helperMaintenanceActive { break }
            try? await Task.sleep(for: .milliseconds(10))
        }

        #expect(engine.helperMaintenanceActive)
        #expect(commander.log == ["target"])

        commander.releaseTarget()

        await updating.value

        let began = await maintenance.value

        #expect(began)
        #expect(commander.log == ["target", "restore"])

        engine.endHelperMaintenance()
    }
}

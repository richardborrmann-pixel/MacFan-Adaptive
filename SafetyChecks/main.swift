import Foundation
import MacFanCore
import SMCKit

var passed = 0
var failed = 0

func check(_ name: String, _ result: Bool) {
    if result {
        passed += 1
        print("PASS: \(name)")
    } else {
        failed += 1
        print("FAIL: \(name)")
    }
}

func reading(
    _ category: SensorCategory,
    _ temperature: Double
) -> SensorReading {
    let sensor = Sensor(
        id: "test.\(category.rawValue)",
        name: category.rawValue,
        category: category,
        source: .smc,
        rawKey: "TEST",
        isIdentified: true
    )

    return SensorReading(
        sensor: sensor,
        celsius: temperature
    )
}

func snapshot(
    cpu: Double = 60,
    ram: Double = 55,
    missing: SensorCategory? = nil,
    seconds: Double = 0
) -> HardwareSnapshot {

    let readings = [
        reading(.cpu, cpu),
        reading(.gpu, 55),
        reading(.memory, ram),
        reading(.storage, 45),
        reading(.power, 50)
    ].filter { $0.sensor.category != missing }

    return HardwareSnapshot(
        date: Date(timeIntervalSince1970: seconds),
        readings: readings,
        fans: (0..<2).map {
            FanStatus(index: $0, name: "Fan \($0)", currentRPM: 1100,
                      minimumRPM: 1100, maximumRPM: 2750,
                      targetRPM: 1100, isManual: false)
        },
        battery: nil
    )
}

var settings = CoolingSettings()
settings.mode = .curve
settings.source = .imacProComponents
settings.preset = .quiet

let normal = snapshot()

var planner = CoolingPlanner()

let preview = ComponentCurves.preview(
    settings: settings,
    snapshot: normal
)

let decision = planner.decide(
    settings: settings,
    snapshot: normal
)

check("Komponentenvorschau verfuegbar und Automatik bei geringer Last",
      preview != nil && decision == .system(.userChoice))

let categories: [SensorCategory] = [
    .cpu, .gpu, .memory, .storage, .power
]

for category in categories {
    var testPlanner = CoolingPlanner()

    _ = testPlanner.decide(
        settings: settings,
        snapshot: normal
    )

    check(
        "Sensorausfall \(category.rawValue)",
        testPlanner.decide(
            settings: settings,
            snapshot: snapshot(missing: category)
        ) == .system(.noData)
    )
}

for category in categories {
    var testPlanner = CoolingPlanner()

    check(
        "Fehlender Sensor beim Start \(category.rawValue)",
        testPlanner.decide(
            settings: settings,
            snapshot: snapshot(missing: category)
        ) == .system(.noData)
    )
}

var emergency = CoolingPlanner()

check(
    "Kritische CPU-Temperatur",
    emergency.decide(
        settings: settings,
        snapshot: snapshot(
            cpu: SensorCategory.cpu.thresholds.critical + 1
        )
    ) == .system(.emergency)
)

check(
    "Notfall bleibt bei Sensorausfall erhalten",
    emergency.decide(
        settings: settings,
        snapshot: snapshot(missing: .cpu)
    ) == .system(.emergency)
)

var invalid = CoolingPlanner()

check(
    "Ungueltige CPU-Temperatur NaN",
    invalid.decide(
        settings: settings,
        snapshot: snapshot(cpu: .nan)
    ) == .system(.noData)
)

var custom = settings
custom.preset = .custom

var customPlanner = CoolingPlanner()

check(
    "Nicht unterstuetztes Komponentenprofil",
    customPlanner.decide(
        settings: custom,
        snapshot: normal
    ) == .system(.noData)
)

var automatic = settings
automatic.mode = .automatic

check(
    "Apple-Automatik",
    planner.decide(
        settings: automatic,
        snapshot: normal
    ) == .system(.userChoice)
)

var governor = SpeedGovernor()

_ = governor.next(
    target: 0.2,
    at: Date(timeIntervalSince1970: 0)
)

check(
    "Sofortige Drehzahlerhoehung",
    governor.next(
        target: 0.9,
        at: Date(timeIntervalSince1970: 1)
    ) == 0.9
)

let reduced = governor.next(
    target: 0.2,
    at: Date(timeIntervalSince1970: 2)
)

check(
    "Verzoegerte Drehzahlabsenkung",
    abs(reduced - 0.86) < 0.0001
)


// MARK: Simulated SMC hardware

final class VirtualSMC: SMCKeyAccess {
    var values: [String: Double] = [
        "FNum": 2,
        "F0Ac": 1500, "F1Ac": 1500,
        "F0Mn": 1100, "F1Mn": 1100,
        "F0Mx": 2750, "F1Mx": 2750,
        "F0Tg": 1500, "F1Tg": 1500,
        "F0Md": 0, "F1Md": 0
    ]

    var ignoredWrites: Set<String> = []
    var failingWrites: Set<String> = []

    func double(_ key: SMCKey) -> Double? {
        values[key.name]
    }

    func contains(_ key: SMCKey) -> Bool {
        values[key.name] != nil
    }

    func write(_ key: SMCKey, value: Double) throws {
        if failingWrites.contains(key.name) {
            throw SMCError.writeNotApplied(key: key.name)
        }

        if !ignoredWrites.contains(key.name) {
            values[key.name] = value
        }
    }

    var automatic: Bool {
        values["F0Md"] == 0 &&
        values["F1Md"] == 0
    }
}

func runSMCTests() {
    let smc = VirtualSMC()

    let fans = SMCFanControl(
        smc: smc,
        modeSwitchAttempts: 2,
        modeSwitchInterval: 0
    )

    let session = FanControlSession(
        fans: fans,
        watchdogTimeout: 20
    )

    let start = Date(timeIntervalSince1970: 1000)

    do {
        try session.setTarget(
            rpm: 1800, fan: 0, at: start
        )
        try session.setTarget(
            rpm: 1800, fan: 1, at: start
        )

        check(
            "SMC: Beide Luefter manuell",
            smc.values["F0Md"] == 1 &&
            smc.values["F1Md"] == 1
        )

        check(
            "SMC: Solldrehzahl bestaetigt",
            smc.values["F0Tg"] == 1800 &&
            smc.values["F1Tg"] == 1800
        )

        check(
            "SMC: Watchdog vor Zeitlimit",
            session.checkWatchdog(
                at: start + 10
            ) == .idle
        )

        check(
            "SMC: Watchdog nach Zeitlimit",
            session.checkWatchdog(
                at: start + 26
            ) == .returnedFans &&
            smc.automatic &&
            !session.isControlling
        )

        // Simulate an accepted but unapplied target.
        smc.ignoredWrites = ["F0Tg"]

        do {
            try session.setTarget(
                rpm: 2000, fan: 0, at: start + 30
            )
            check("SMC: Ignorierter Schreibbefehl", false)
        } catch {
            check(
                "SMC: Ignorierter Schreibbefehl",
                smc.automatic && !session.isControlling
            )
        }

        smc.ignoredWrites = []

        // Simulate failure on the second fan.
        try session.setTarget(
            rpm: 1900, fan: 0, at: start + 40
        )

        smc.failingWrites = ["F1Tg"]

        do {
            try session.setTarget(
                rpm: 1900, fan: 1, at: start + 40
            )
            check("SMC: Teilweiser Schreibfehler", false)
        } catch {
            check(
                "SMC: Teilweiser Schreibfehler",
                smc.automatic && !session.isControlling
            )
        }

        smc.failingWrites = []

        // Simulate a failed automatic restore.
        try session.setTarget(
            rpm: 2000, fan: 0, at: start + 50
        )

        smc.failingWrites = ["F0Md"]

        check(
            "SMC: Fehlgeschlagene Rueckgabe erkannt",
            session.checkWatchdog(
                at: start + 76
            ) == .restoreFailed &&
            session.isControlling
        )

        smc.failingWrites = []

        check(
            "SMC: Watchdog wiederholt Rueckgabe",
            session.checkWatchdog(
                at: start + 81
            ) == .returnedFans &&
            smc.automatic &&
            !session.isControlling
        )

        // Verify hardware limits.
        try session.setTarget(
            rpm: 9000, fan: 0, at: start + 90
        )

        check(
            "SMC: Maximale Drehzahl begrenzt",
            smc.values["F0Tg"] == 2750
        )

        try session.setTarget(
            rpm: 100, fan: 0, at: start + 91
        )

        check(
            "SMC: Minimale Drehzahl eingehalten",
            smc.values["F0Tg"] == 1100
        )

        try session.restore()

        check(
            "SMC: Abschliessende Apple-Automatik",
            smc.automatic && !session.isControlling
        )

    } catch {
        check("SMC: Unerwarteter Fehler \(error)", false)
    }
}

runSMCTests()



// MARK: FanControlEngine safety tests

@MainActor
final class EngineTestCommander: FanCommanding {
    var isReady = true
    var failTarget = true
    var failRestore = false
    var targets = 0
    var restores = 0

    func setTarget(
        rpm: Double,
        fanIndex: Int
    ) async throws {
        targets += 1

        if failTarget {
            throw NSError(domain: "SMCTest", code: 1)
        }
    }

    func restoreSystemControl() async throws {
        restores += 1

        if failRestore {
            throw NSError(domain: "SMCTest", code: 2)
        }
    }

    func restoreSystemControlBlocking() {
        restores += 1
    }
}

@MainActor
func runEngineTests() async {

    let commander = EngineTestCommander()
    let engine = FanControlEngine(commander: commander)

    let fans = (0..<2).map {
        FanStatus(
            index: $0,
            name: "Fan \($0)",
            currentRPM: 1500,
            minimumRPM: 1100,
            maximumRPM: 2750,
            targetRPM: nil,
            isManual: false
        )
    }

    let hardware = HardwareSnapshot(
        date: Date(),
        readings: [
            reading(.cpu, 60),
            reading(.gpu, 55),
            reading(.memory, 55),
            reading(.storage, 45),
            reading(.power, 50)
        ],
        fans: fans,
        battery: nil
    )

    var manual = CoolingSettings()
    manual.mode = .max

    var auto = CoolingSettings()
    auto.mode = .automatic

    await engine.update(
        settings: auto, snapshot: hardware
    )

    commander.failRestore = true

    await engine.update(
        settings: manual, snapshot: hardware
    )

    let failedState: Bool
    if case .failed = engine.state {
        failedState = true
    } else {
        failedState = false
    }

    check(
        "Engine: Schreibfehler erkannt",
        failedState && commander.targets == 1
    )

    let previousTargets = commander.targets
    let previousRestores = commander.restores

    for _ in 0..<5 {
        await engine.update(
            settings: manual, snapshot: hardware
        )
    }

    check(
        "Engine: Keine erneuten Schreibversuche",
        commander.targets == previousTargets
    )

    check(
        "Engine: Rueckgabe wird erneut versucht",
        commander.restores > previousRestores
    )

    commander.isReady = false

    await engine.update(
        settings: auto, snapshot: hardware
    )

    let stillFailed: Bool
    if case .failed = engine.state {
        stillFailed = true
    } else {
        stillFailed = false
    }

    check(
        "Engine: Keine falsche Automatikbestaetigung",
        stillFailed
    )

    commander.isReady = true
    commander.failRestore = false

    await engine.update(
        settings: auto, snapshot: hardware
    )

    check(
        "Engine: Automatik setzt Fehlersperre zurueck",
        engine.state == .system
    )

    commander.failTarget = false

    await engine.update(
        settings: manual, snapshot: hardware
    )

    check(
        "Engine: Bewusste Neuaktivierung moeglich",
        engine.state == .controlling(speed: 1) &&
        commander.targets == previousTargets + 2
    )

    await engine.update(
        settings: auto, snapshot: hardware
    )
}

await runEngineTests()

@MainActor
final class StartProtectionTestClock {
    var now: TimeInterval = 1000
}

@MainActor
func runStartProtectionTests() async {
    let clock = StartProtectionTestClock()
    let commander = EngineTestCommander()
    commander.failTarget = false
    let engine = FanControlEngine(commander: commander, startProtection: 120, uptime: { clock.now })
    var manual = CoolingSettings()
    manual.mode = .max
    let hardware = snapshot()
    await engine.update(settings: manual, snapshot: hardware)
    check("Startschutz: keine manuellen Befehle beim Start", commander.targets == 0 && engine.state == .system && engine.startProtectionRemaining == 120)
    clock.now = 1119
    await engine.update(settings: manual, snapshot: hardware)
    check("Startschutz: Sperre bis Sekunde 119", commander.targets == 0 && engine.startProtectionRemaining == 1)
    clock.now = 1120
    await engine.update(settings: manual, snapshot: hardware)
    check("Startschutz: Freigabe nach 120 Sekunden", commander.targets == 2 && engine.state == .controlling(speed: 1))
    await engine.suspend()
    clock.now = 2000
    engine.resume()
    await engine.update(settings: manual, snapshot: hardware)
    check("Startschutz: erneute Sperre nach Ruhezustand", commander.targets == 2 && engine.startProtectionRemaining == 120 && engine.state == .system)
    manual.mode = .fixed
    await engine.update(settings: manual, snapshot: hardware)
    manual.mode = .curve
    await engine.update(settings: manual, snapshot: hardware)
    check("Startschutz: Moduswechsel umgeht Sperre nicht", commander.targets == 2)
    let failing = EngineTestCommander()
    failing.failRestore = true
    let blocked = FanControlEngine(commander: failing, startProtection: 120, uptime: { clock.now })
    manual.mode = .max
    await blocked.update(settings: manual, snapshot: hardware)
    let failedState: Bool
    if case .failed = blocked.state { failedState = true } else { failedState = false }
    check("Startschutz: fehlgeschlagene Rueckgabe bleibt gesperrt", failedState && failing.targets == 0)
}
await runStartProtectionTests()



// MARK: Adaptive cooling tests
func adaptiveSnapshot(cpu: Double = 60, ram: Double = 55, seconds: Double,
                      manual: Bool = false, rpm: Double = 1100,
                      missing: SensorCategory? = nil, mixed: Bool = false,
                      known: Bool = true) -> HardwareSnapshot {
    let base = snapshot(cpu: cpu, ram: ram, missing: missing, seconds: seconds)
    let fans = (0..<2).map {
        FanStatus(index: $0, name: "Fan \($0)", currentRPM: rpm,
                  minimumRPM: 1100, maximumRPM: 2750,
                  targetRPM: rpm, isManual: mixed ? $0 == 0 : manual,
                  hasKnownLimits: known)
    }
    return HardwareSnapshot(date: base.date, readings: base.readings, fans: fans, battery: nil)
}

func runAdaptiveTests() {
    var s = CoolingSettings()
    s.mode = .curve; s.source = .imacProComponents; s.preset = .quiet
    var p = CoolingPlanner()
    check("Adaptiv: Normalbetrieb Apple", p.decide(settings: s, snapshot: adaptiveSnapshot(seconds: 0)) == .system(.userChoice))
    var d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: 5))
    check("Adaptiv: Kurze CPU-Spitze ignoriert", d == .system(.userChoice))
    _ = p.decide(settings: s, snapshot: adaptiveSnapshot(seconds: 10))
    for i in stride(from: 15, through: 35, by: 5) {
        d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: Double(i), rpm: 1500))
    }
    let engaged: Bool
    if case .manual(let speed, _) = d {
        engaged = abs(1100 + 1650 * speed - 1500) < 0.01
    } else { engaged = false }
    check("Adaptiv: Uebernahme nach 20s auf Apple-Referenz", engaged)
    d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 80, seconds: 40, manual: true, rpm: 2200))
    if case .manual(let speed, _) = d { check("Adaptiv: Leise +125 RPM in 5s", abs(1100 + 1650 * speed - 1625) < 0.01) }
    else { check("Adaptiv: Leise +125 RPM in 5s", false) }
    d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 74, seconds: 45, manual: true, rpm: 2200))
    if case .manual = d { check("Adaptiv: Keine sofortige Rueckgabe", true) }
    else { check("Adaptiv: Keine sofortige Rueckgabe", false) }
    var floorOK = true
    for i in stride(from: 50, through: 75, by: 5) {
        d = p.decide(settings: s, snapshot: adaptiveSnapshot(seconds: Double(i), manual: true, rpm: 1800))
        if i < 75 {
            if case .manual(let speed, _) = d { floorOK = floorOK && (1100 + 1650 * speed >= 1499.99) }
            else { floorOK = false }
        }
    }
    check("Adaptiv: Referenzdrehzahl nicht unterschritten", floorOK)
    check("Adaptiv: Rueckgabe nach 30s Abkuehlung", d == .system(.userChoice))
    p = CoolingPlanner()
    for i in stride(from: 0, through: 25, by: 5) {
        d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: Double(i), rpm: 2500))
    }
    check("Adaptiv: Apple kuehlt bereits ausreichend", d == .system(.userChoice))
    p = CoolingPlanner()
    _ = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: 0))
    check("Adaptiv: Messluecke setzt Wartezeit zurueck", p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: 30)) == .system(.userChoice))
    check("Adaptiv: Gemischter Lueftermodus abgelehnt", p.decide(settings: s, snapshot: adaptiveSnapshot(seconds: 35, mixed: true)) == .system(.noData))
    check("Adaptiv: Unbekannte Drehzahlgrenzen abgelehnt", p.decide(settings: s, snapshot: adaptiveSnapshot(seconds: 40, known: false)) == .system(.noData))
    p = CoolingPlanner()
    _ = p.decide(settings: s, snapshot: adaptiveSnapshot(seconds: 0))
    check("Adaptiv: Notfall trotz fehlendem Sensor", p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: SensorCategory.cpu.thresholds.critical + 1, seconds: 5, missing: .gpu)) == .system(.emergency))
    // Periodic re-evaluation of the Apple controller while supplemental cooling is active.
    p = CoolingPlanner()
    for i in stride(from: 0, through: 20, by: 5) {
        d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: Double(i)))
    }
    for i in stride(from: 25, through: 140, by: 5) {
        d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: Double(i), manual: true, rpm: 2200))
    }
    check("Adaptiv: Apple nach 120s erneut pruefen", d == .system(.userChoice))
}
runAdaptiveTests()

func runGentleRampTests() {
    for (preset, temp, delay, rate) in [(CurvePreset.quiet, 79.0, 20, 25.0), (.balanced, 76.0, 10, 50.0), (.performance, 74.0, 4, 100.0)] {
        var s = CoolingSettings()
        s.mode = .curve; s.source = .imacProComponents; s.preset = preset
        var p = CoolingPlanner()
        var d = CoolingDecision.system(.userChoice)
        for i in 0...delay {
            d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: temp, seconds: Double(i), rpm: 1500))
        }
        if case .manual(let speed, _) = d {
            check("Ramp: \(preset) Apple-Referenz", abs(1100 + 1650 * speed - 1500) < 0.01)
        } else { check("Ramp: \(preset) Apple-Referenz", false) }
        d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: temp, seconds: Double(delay) + 2, manual: true, rpm: 1500))
        if case .manual(let speed, _) = d {
            check("Ramp: \(preset) RPM pro Sekunde", abs(1100 + 1650 * speed - (1500 + 2 * rate)) < 0.01)
        } else { check("Ramp: \(preset) RPM pro Sekunde", false) }
        d = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: temp + 3, seconds: Double(delay) + 4, manual: true, rpm: 1500))
        check("Ramp: \(preset) rascher Temperaturanstieg", d == .system(.userChoice) || d == .system(.emergency))
    }
    var s = CoolingSettings()
    s.mode = .curve; s.source = .imacProComponents; s.preset = .quiet
    var p = CoolingPlanner()
    for i in 0...20 { _ = p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: Double(i), rpm: 1500)) }
    var h = adaptiveSnapshot(cpu: 79, seconds: 22, manual: true, rpm: 1500)
    h.fans = (0..<2).map { FanStatus(index: $0, name: "Fan \($0)", currentRPM: 1500, minimumRPM: 1100, maximumRPM: 2600, targetRPM: 1500, isManual: true) }
    let d = p.decide(settings: s, snapshot: h)
    if case .manual(let speed, _) = d { check("Ramp: wechselndes SMC-Maximum", abs(1100 + 1500 * speed - 1550) < 0.01) }
    else { check("Ramp: wechselndes SMC-Maximum", false) }
    check("Ramp: Sensorausfall waehrend Uebernahme", p.decide(settings: s, snapshot: adaptiveSnapshot(cpu: 79, seconds: 24, manual: true, rpm: 1550, missing: .gpu)) == .system(.noData))
}
runGentleRampTests()

check("Hardware: iMac Pro Intel allowed", HardwareControlPolicy.allows(model: "iMacPro1,1", nativeIntel: true))
check("Hardware: other Intel blocked", !HardwareControlPolicy.allows(model: "iMac19,1", nativeIntel: true))
check("Hardware: ARM blocked", !HardwareControlPolicy.allows(model: "iMacPro1,1", nativeIntel: false))
check("Hardware: unknown model blocked", !HardwareControlPolicy.allows(model: nil, nativeIntel: true))
check("Hardware: exact model required", !HardwareControlPolicy.allows(model: "iMacPro1,10", nativeIntel: true))
#if arch(arm64)
check("Hardware: actual ARM build blocked", !HardwareControlPolicy.isAllowed)
#else
check("Hardware: runtime allowlist consistent", !HardwareControlPolicy.isAllowed || HardwareControlPolicy.currentModel == "iMacPro1,1")
#endif
check("Sensors: Mac17,7 Tf06 unverified", !SensorCatalog.classify(smcKey: "Tf06", model: "Mac17,7").isIdentified)
check("Sensors: Mac17,7 Tf16 unverified", SensorCatalog.classify(smcKey: "Tf16", model: "Mac17,7").category == .other)
check("Sensors: Mac17,7 Tp00 retained", SensorCatalog.classify(smcKey: "Tp00", model: "Mac17,7").category == .cpu)
check("Sensors: Mac17,7 Tf04 retained", SensorCatalog.classify(smcKey: "Tf04", model: "Mac17,7").isIdentified)
check("Sensors: iMac classification unchanged", SensorCatalog.classify(smcKey: "Tf06", model: "iMacPro1,1").isIdentified)
check("Sensors: unknown model unchanged", SensorCatalog.classify(smcKey: "Tf06").isIdentified)
let uncertain = SensorCatalog.classify(smcKey: "Tf06", model: "Mac17,7")
let rawReading = SensorReading(sensor: Sensor(id: "smc.Tf06", name: uncertain.nameTemplate, category: uncertain.category, source: .smc, rawKey: "Tf06", isIdentified: uncertain.isIdentified), celsius: 92.52)
let rawSnapshot = HardwareSnapshot(date: Date(), readings: [rawReading, reading(.cpu, 62)], fans: [], battery: nil)
check("Sensors: raw value retained", rawSnapshot.reading(id: "smc.Tf06")?.celsius == 92.52)
check("Sensors: unverified excluded from CPU peak", rawSnapshot.hottest(in: [.cpu])?.celsius == 62)
check("Sensors: unverified not a system alarm", rawSnapshot.worstLevel == .cool)
// MARK: Monitoring cadence (no hardware writes)
func cadence(base: Double = 2, control: Bool = false, visible: Bool = false,
             battery: Bool? = false, continuous: Bool = false) -> Double {
    MonitoringCadence.interval(base: base, allowsFanControl: control,
        visible: visible, onBattery: battery, requiresContinuousSampling: continuous)
}
check("Cadence: visible retains base", cadence(visible: true) == 2)
check("Cadence: adapter background", cadence() == 5)
check("Cadence: battery background", cadence(battery: true) == 10)
check("Cadence: fan-control Mac unchanged", cadence(base: 1, control: true, battery: true) == 1)
check("Cadence: continuous sampling unchanged", cadence(battery: true, continuous: true) == 2)
check("Cadence: unknown power source", cadence(battery: nil) == 5)
check("Cadence: selected slower interval respected", cadence(base: 5, visible: true) == 5)
check("Cadence: invalid base fallback", cadence(base: .nan, visible: true) == 2)
check("Cadence: battery cache in foreground", MonitoringCadence.batteryInterval(monitoringInterval: 2, allowsFanControl: false) == 5)
check("Cadence: battery cache in idle mode", MonitoringCadence.batteryInterval(monitoringInterval: 10, allowsFanControl: false) == 30)
check("Cadence: battery cache on fan-control Mac unchanged", MonitoringCadence.batteryInterval(monitoringInterval: 10, allowsFanControl: true) == 5)

var availability = HardwareSnapshot.empty
check("Availability: missing count is not fanless", !availability.isConfirmedFanless)
check("Availability: missing count is incomplete", availability.hasIncompleteFanReadings)
availability.reportedFanCount = 0
check("Availability: reported zero is fanless", availability.isConfirmedFanless)
check("Availability: zero count is complete", !availability.hasIncompleteFanReadings)
availability.reportedFanCount = 2
check("Availability: missing fan readings are not fanless", !availability.isConfirmedFanless && availability.hasIncompleteFanReadings)
availability.fans = [FanStatus(index: 0, name: "Fan", currentRPM: 0, minimumRPM: 1000, maximumRPM: 3000, targetRPM: 0, isManual: false)]
check("Availability: stopped fan is still present", !availability.isConfirmedFanless && availability.hasIncompleteFanReadings)
availability.reportedFanCount = 1
check("Availability: complete stopped fan", !availability.hasIncompleteFanReadings)
check("Availability: empty temperatures not verified", !availability.hasIdentifiedSafetyReadings)
availability.readings = [rawReading]
check("Availability: unidentified temperatures not verified", !availability.hasIdentifiedSafetyReadings)
availability.readings.append(reading(.cpu, 45))
check("Availability: identified CPU temperature", availability.hasIdentifiedSafetyReadings)
// MARK: Conservative model labels and diagnostics
check("Identity: M5 Max test model family", HardwareIdentity.family(model: "Mac17,7") == "MacBook Pro")
check("Identity: iMac Pro family", HardwareIdentity.family(model: "iMacPro1,1") == "iMac Pro")
check("Identity: legacy MacBook Air family", HardwareIdentity.family(model: "MacBookAir10,1") == "MacBook Air")
check("Identity: legacy Mac mini family", HardwareIdentity.family(model: "Macmini8,1") == "Mac mini")
check("Identity: generic Mac ID not guessed", HardwareIdentity.family(model: "Mac99,1") == "Unknown Mac")
check("Identity: malformed ID not guessed", HardwareIdentity.family(model: "MacBookProFake") == "Unknown Mac")
check("Identity: absent ID", HardwareIdentity.family(model: nil) == "Unknown Mac")
check("Identity: OS core names retained", HardwareIdentity.coreDescription(total: 18, levels: [("Efficiency", 6), ("Performance", 12)]) == "18 (6 Efficiency, 12 Performance)")
check("Identity: missing core name neutral", HardwareIdentity.coreDescription(total: 8, levels: [(nil, 2), (nil, 6)]) == "8 (2 level 0, 6 level 1)")
check("Identity: incomplete topology fallback", HardwareIdentity.coreDescription(total: 18, levels: [("Performance", 6), ("Efficiency", 4)]) == "18")
check("Catalog: exact CPU label", SensorCatalog.classify(smcKey: "TC0P", model: "Mac17,7").nameTemplate == "CPU Proximity")
check("Catalog: iMac Pro label preserved", SensorCatalog.classify(smcKey: "TC0P", model: "iMacPro1,1").nameTemplate == "CPU Proximity #")
print("Hardware: \(HardwareControlPolicy.currentModel ?? "unknown"), fan writes allowed: \(HardwareControlPolicy.isAllowed)")

print("")
print("================================")
print("Bestanden: \(passed)")
print("Fehlgeschlagen: \(failed)")
print("================================")

exit(failed == 0 ? 0 : 1)

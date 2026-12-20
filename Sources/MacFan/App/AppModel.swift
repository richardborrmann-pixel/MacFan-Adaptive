import AppKit
import IOKit.ps
import MacFanCore
import Observation
import os
import OSLog
import SMCKit

/// The single source of truth for the UI. Polls the hardware, drives fan control,
/// alerts and logging, and reacts to sleep/wake and termination.
@Observable
final class AppModel {
    static let shared = AppModel()

    let preferences = Preferences()
    let helper = HelperManager()
    let updates = UpdateManager()
    @ObservationIgnored private(set) lazy var windows = WindowPresenter { [preferences] in preferences.showsDockIcon }
    let cooling: FanControlEngine
    let allowsFanControl = HardwareControlPolicy.isAllowed

    /// The latest readings. Always current for code that asks; views reading it are only
    /// refreshed while some window or the menu bar panel is on screen (see `keepDisplayCurrent`).
    var snapshot: HardwareSnapshot {
        _ = displayRevision
        return liveSnapshot
    }

    /// Like `snapshot`: always recorded, but only pushed to views while they can be seen.
    var history: HistoryStore {
        _ = displayRevision
        return liveHistory
    }
    /// Hot moments and cooling history. Like `snapshot`, only pushed to views while visible.
    var insights: InsightsData {
        _ = displayRevision
        return liveInsights
    }

    /// The hot moment happening right now, if any.
    /// This week's cooling against the weeks before, under whoever drives the fans now
    /// (macOS when it's Fixed Speed or Max). `nil` until there's enough to compare.
    var coolingComparison: CoolingComparison? {
        _ = displayRevision
        let controller = preferences.cooling.learningController ?? .macOS
        let now = Date()
        // The log changes by a minute at a time, so once an hour is fresh enough.
        let key = "\(controller.key)|\(liveInsights.cooling.entries.count)|\(Int(now.timeIntervalSinceReferenceDate / 3600))"
        if let cached = comparisonCache, cached.key == key { return cached.value }
        let value = liveInsights.cooling.comparison(under: controller, now: now)
        comparisonCache = (key, value)
        return value
    }

    /// Progress of the controller actually driving the fans, cached for visible UI only.
    /// Fixed/max control has no learning controller while MacFan is driving the fans.
    var coolingLearningProgress: CoolingLearningProgress? {
        _ = displayRevision
        let controller: CoolingController? = if case .controlling = cooling.state {
            preferences.cooling.learningController
        } else { .macOS }
        guard let controller else { return nil }
        let now = Date()
        let key = "\(controller.key)|\(coolingLearningRevision)|\(Int(now.timeIntervalSinceReferenceDate / 3600))"
        if let cached = learningProgressCache, cached.key == key { return cached.value }
        let value = liveInsights.cooling.learningProgress(under: controller, now: now)
        learningProgressCache = (key, value)
        return value
    }

    var fanUsage: FanUsageData {
        _ = displayRevision
        return fanUsageRecorder.data
    }

    var fanUsageStorageProblem: Bool {
        _ = displayRevision
        return fanUsageLoadFailed || fanUsageSaveFailed
    }

    var batteryLearning: BatteryLearningLog {
        _ = displayRevision
        return batteryLearningLog
    }

    var batteryLearningStorageProblem: Bool {
        _ = displayRevision
        return batteryLearningLoadFailed || batteryLearningSaveFailed
    }

    var hotMomentInProgress: HotMoment? {
        _ = displayRevision
        return hotMoments.inProgress
    }

    private(set) var thermalState = ProcessInfo.processInfo.thermalState
    private(set) var hasStarted = false
    /// Busiest apps, busiest first. Only kept current while a view showing them is on screen.
    private(set) var topApps: [AppActivity] = []
    /// How busy the whole Mac is, 0…100. Kept current alongside `topApps`.
    private(set) var cpuBusy: Double?
    /// What the menu bar shows. Assigned only when it changes, so the status item isn't
    /// redrawn on every refresh.
    private(set) var menuBarContent = MenuBarContent(symbol: "thermometer.medium", text: nil)

    @ObservationIgnored private var pendingMenuBarContent: MenuBarContent?
    @ObservationIgnored private var menuBarPublishPending = false
    @ObservationIgnored private var liveSnapshot = HardwareSnapshot.empty
    @ObservationIgnored private var displaySummaryCache = SnapshotDisplaySummaries(snapshot: .empty)
    @ObservationIgnored private var liveHistory = HistoryStore()
    /// Bumped on each refresh while UI is visible. Hidden SwiftUI views still re-render and
    /// re-measure when what they read changes, so readings only reach views through this.
    private var displayRevision = 0
    @ObservationIgnored private var visibleViews = 0

    @ObservationIgnored private var liveInsights = InsightsData()
    @ObservationIgnored private var comparisonCache: (key: String, value: CoolingComparison?)?
    @ObservationIgnored private var learningProgressCache: (key: String, value: CoolingLearningProgress)?
    @ObservationIgnored private var coolingLearningRevision = 0
    @ObservationIgnored private var hotMoments = HotMomentRecorder()
    @ObservationIgnored private var coolingSampler = CoolingSampler()
    @ObservationIgnored private var cpuShare = CPUShareMeter()
    @ObservationIgnored private let insightsFile = InsightsFile(url: Bundle.main.bundleIdentifier == SparkleUpdatePolicy.testID
        ? URL.applicationSupportDirectory.appending(path: "MacFan Adaptive Sparkle Test/insights.json")
        : InsightsFile.defaultURL)
    @ObservationIgnored private var fanUsageRecorder = FanUsageRecorder()
    @ObservationIgnored private var fanUsageLoadFailed = false
    @ObservationIgnored private var fanUsageSaveFailed = false
    @ObservationIgnored private var fanUsageChanged = false
    @ObservationIgnored private var fanUsageLastSave = Date()
    @ObservationIgnored private var fanUsageSuspended = false
    @ObservationIgnored private var fanUsageGeneration = 0
    @ObservationIgnored private lazy var fanUsageFile = FanUsageFile(
        url: insightsFile.url.deletingLastPathComponent().appending(path: "fan-usage.json"))
    @ObservationIgnored private var batteryLearningLog = BatteryLearningLog()
    @ObservationIgnored private var batteryLearningLoadFailed = false
    @ObservationIgnored private var batteryLearningDirty = false
    @ObservationIgnored private var batteryLearningSaveFailed = false
    @ObservationIgnored private var batteryLearningLastSaveAttempt = Date.distantPast
    @ObservationIgnored private lazy var batteryLearningFile = BatteryLearningFile(
        url: insightsFile.url.deletingLastPathComponent().appending(path: "battery-learning.json"))
    @ObservationIgnored private var insightsChanged = false
    @ObservationIgnored private var lastInsightsSave = Date()

    @ObservationIgnored private let monitor = HardwareMonitor()
    @ObservationIgnored private var lastCoolingState = ""
    @ObservationIgnored private let activity = ActivityMonitor()
    @ObservationIgnored private var activityWatchers = 0
    @ObservationIgnored private var lastActivitySample = Date.distantPast
    @ObservationIgnored private var powerSourceNotification: CFRunLoopSource?
    @ObservationIgnored private var isOnBattery: Bool?
    @ObservationIgnored private let alerts = AlertCenter()
    @ObservationIgnored private let logger = CSVLogger(directory: Bundle.main.bundleIdentifier == SparkleUpdatePolicy.testID
        ? URL.applicationSupportDirectory.appending(path: "MacFan Adaptive Sparkle Test/Logs", directoryHint: .isDirectory)
        : CSVLogger.defaultDirectory)
    @ObservationIgnored private let log = Logger(subsystem: "io.github.richardborrmann-pixel.MacFanAdaptive", category: "model")
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var pendingSleep: Task<Void, Never>?
    @ObservationIgnored private var lastLogged = Date.distantPast
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        cooling = FanControlEngine(commander: helper, startProtection: 120)
    }

    var logDirectory: URL { logger.directory }

    // MARK: Lifecycle

    func start() {
        guard loop == nil else { return }
        do {
            fanUsageRecorder = FanUsageRecorder(data: try fanUsageFile.load())
        } catch {
            fanUsageLoadFailed = true
            log.error("Local fan usage file unreadable; preserving it without changes.")
        }
        do {
            batteryLearningLog = try batteryLearningFile.load()
        } catch {
            batteryLearningLoadFailed = true
            log.error("Local battery learning file unreadable; preserving it without changes.")
        }
        let loaded = insightsFile.loadReportingProblems()
        liveInsights = loaded.insights
        if let problem = loaded.problem {
            log.error("Insights file unreadable, moved to \(loaded.setAside?.lastPathComponent ?? "nowhere", privacy: .public): \(problem, privacy: .public)")
        }
        if !allowsFanControl {
            preferences.cooling.mode = .automatic
            preferences.powerProfiles.isEnabled = false
        }
        updates.start()
        observeSystemEvents()
        observePowerSource()
        loop = Task { [weak self] in
            await self?.helper.refresh()
            while let self, !Task.isCancelled {
                await self.tick()
                let interval = self.monitoringInterval
                let sleep = Task { _ = try? await Task.sleep(for: .seconds(interval)) }
                self.pendingSleep = sleep
                await sleep.value
                self.pendingSleep = nil
            }
        }
    }

    /// Runs the next tick now instead of waiting — so a mode change takes effect immediately.
    func refreshNow() {
        pendingSleep?.cancel()
    }

    func prepareForTermination() {
        updates.stop()
        loop?.cancel()
        pendingSleep?.cancel()
        if allowsFanControl { cooling.shutdown() }
        saveInsights()
        fanUsageSuspended = true
        fanUsageGeneration &+= 1
        fanUsageRecorder.breakSequence()
        saveFanUsage()
        saveBatteryLearning()
        pendingMenuBarContent = nil
        windows.stop()
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        if let source = powerSourceNotification {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
            powerSourceNotification = nil
        }
        Task { await logger.close() }
    }

    // MARK: Derived state

    var summaries: [CategorySummary] {
        _ = displayRevision
        return displaySummaryCache.summaries(includeUnidentified: preferences.showsUnidentifiedSensors)
    }

    var visibleReadings: [SensorReading] {
        snapshot.readings
            .filter { preferences.showsUnidentifiedSensors || $0.sensor.isIdentified ||
                ($0.sensor.source == .smc && ($0.sensor.rawKey == "Tf06" || $0.sensor.rawKey == "Tf16")) }
            .sorted(by: SensorReading.displayOrder)
    }

    var status: ThermalStatus {
        ThermalStatus(snapshot: snapshot, thermalState: thermalState, hasStarted: hasStarted, language: preferences.language)
    }

    /// What the menu bar shows: the chosen sensor, else the hottest CPU.
    var menuBarReading: SensorReading? {
        preferences.menuBarSensorID.flatMap(snapshot.reading(id:)) ?? snapshot.hottest(in: [.cpu]) ?? snapshot.hottest()
    }

    var fastestFanRPM: Double? {
        snapshot.fans.map(\.currentRPM).max()
    }

    /// The app most worth mentioning when the Mac is warm: busy enough to matter (half a
    /// core or more), and something the user could quit, so never macOS itself.
    var busiestApp: AppActivity? {
        topApps.first { !$0.isSystemComponent && $0.cpuPercent >= 50 }
    }

    func updateMenuBarContent() {
        let reading = menuBarReading
        let temperature = reading.map { preferences.unit.format($0.celsius) }
        let rpm = fastestFanRPM.map { Int($0.rounded()).formatted() }
        let content = switch preferences.menuBarDisplay {
        case .temperature: MenuBarContent(symbol: (reading?.level ?? .cool).symbol, text: temperature)
        case .fanSpeed: MenuBarContent(symbol: "fan", text: rpm ?? temperature)
        case .both: MenuBarContent(symbol: (reading?.level ?? .cool).symbol,
                                   text: [temperature, rpm].compactMap { $0 }.joined(separator: " · "))
        case .iconOnly: MenuBarContent(symbol: (reading?.level ?? .cool).symbol, text: nil)
        }
        // Preserve the latest reading, but publish only in the default run-loop mode.
        // This avoids refreshing the status item inside this app's event-tracking loop.
        // It does not detect system menus owned by other applications.
        pendingMenuBarContent = content
        guard content != menuBarContent, !menuBarPublishPending else { return }
        menuBarPublishPending = true
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.menuBarPublishPending = false
                guard let latest = self.pendingMenuBarContent else { return }
                self.pendingMenuBarContent = nil
                if latest != self.menuBarContent {
                    self.menuBarContent = latest
                    self.windows.noteLabelPublication()
                }
            }
        }
    }

    // MARK: Visibility

    /// Keeps views supplied with fresh readings for as long as the calling task runs. Use from
    /// `whileVisible` at the root of each window, so nothing off screen is recomputed.
    func keepDisplayCurrent() async {
        guard !Task.isCancelled else { return }
        visibleViews += 1
        if visibleViews == 1, !allowsFanControl { refreshNow() }
        // Catch up at once: readings kept arriving while nothing was shown.
        displayRevision &+= 1
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3600))
        }
        visibleViews -= 1
        if visibleViews == 0, !allowsFanControl { refreshNow() }
    }

    // MARK: App activity

    /// Keeps `topApps` current for as long as the calling task runs. Use from `whileVisible`
    /// on views that show it, so MacFan only walks the process list while someone is looking.
    func watchActivity() async {
        activityWatchers += 1
        if activityWatchers == 1 {
            lastActivitySample = .distantPast
            await sampleActivity()
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3600))
        }
        activityWatchers -= 1
        if activityWatchers == 0 {
            topApps = []
            cpuBusy = nil
        }
    }

    /// Walks the process list when a visible view shows the result, or a hot moment may be
    /// under way. Never otherwise.
    private func sampleActivity() async {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastActivitySample)
        // Process CPU time is cumulative, so sampling less often loses nothing but latency.
        let visibleInterval = allowsFanControl ? 3.5 : 5.0
        guard elapsed >= (activityWatchers > 0 ? visibleInterval : 10) else { return }
        // After a long pause the previous totals would average over minutes; start afresh.
        if elapsed > 30 { await activity.reset() }
        lastActivitySample = now
        guard let apps = await activity.sample(at: now) else { return }
        if activityWatchers > 0 {
            topApps = Array(apps.prefix(5))
            cpuBusy = min(apps.map(\.shareOfMac).reduce(0, +), 100)
        }
        hotMoments.record(apps)
        log.debug("Sampled app activity (\(self.activityWatchers) visible view(s), hot moment: \(self.hotMoments.wantsActivity))")
    }

    // MARK: Tick

    private var monitoringInterval: Double {
        MonitoringCadence.interval(
            base: preferences.refreshInterval,
            allowsFanControl: allowsFanControl,
            visible: visibleViews > 0,
            onBattery: isOnBattery,
            requiresContinuousSampling: !hasStarted || liveSnapshot.readings.isEmpty ||
                ProcessInfo.processInfo.thermalState != .nominal ||
                liveSnapshot.worstLevel >= .hot || hotMoments.wantsActivity ||
                preferences.alertsEnabled || preferences.loggingEnabled
        )
    }

    private func tick() async {
        let batteryInterval = MonitoringCadence.batteryInterval(
            monitoringInterval: monitoringInterval, allowsFanControl: allowsFanControl)
        let usageGeneration = fanUsageGeneration
        let snapshot = await monitor.snapshot(batteryRefreshInterval: batteryInterval)
        liveSnapshot = snapshot
        displaySummaryCache = SnapshotDisplaySummaries(snapshot: snapshot)
        liveHistory.record(snapshot, trackFanRPM: !fanUsageSuspended && usageGeneration == fanUsageGeneration)
        thermalState = ProcessInfo.processInfo.thermalState
        hasStarted = true
        if visibleViews > 0 { displayRevision &+= 1 }

        updateMenuBarContent()
        updateInsights(with: snapshot)
        if activityWatchers > 0 || hotMoments.wantsActivity { await sampleActivity() }

        // iMac Pro thermal safety override
        if thermalState == .serious || thermalState == .critical {
            if preferences.cooling.mode != .automatic {
                preferences.cooling.mode = .automatic
                log.notice("Thermal safety: returning fans to macOS")
            }
        }

        if allowsFanControl {
            var effectiveSettings = preferences.cooling
            if helperOperationActive {
                effectiveSettings.mode = .automatic
            }
            await cooling.update(settings: effectiveSettings, snapshot: snapshot)
        } else {
            if preferences.cooling.mode != .automatic { preferences.cooling.mode = .automatic }
            if preferences.powerProfiles.isEnabled { preferences.powerProfiles.isEnabled = false }
        }
        if cooling.state.logDescription != lastCoolingState {
            lastCoolingState = cooling.state.logDescription
            log.notice("Fan control: \(self.lastCoolingState, privacy: .public) (mode \(self.preferences.cooling.mode.rawValue, privacy: .public))")
        }
        alerts.evaluate(snapshot, preferences: preferences, unit: preferences.unit)

        if !fanUsageLoadFailed, !fanUsageSuspended, usageGeneration == fanUsageGeneration {
            if fanUsageRecorder.record(snapshot) { fanUsageChanged = true }
            if Date().timeIntervalSince(fanUsageLastSave) >= 300 { saveFanUsage() }
        }
        if !batteryLearningLoadFailed, !fanUsageSuspended, usageGeneration == fanUsageGeneration {
            if let sample = snapshot.battery?.learningCapacity,
               batteryLearningLog.record(sample, at: snapshot.date) {
                batteryLearningDirty = true
            }
            if batteryLearningDirty, Date().timeIntervalSince(batteryLearningLastSaveAttempt) >= 300 {
                saveBatteryLearning()
            }
        }

        if preferences.loggingEnabled, snapshot.date.timeIntervalSince(lastLogged) >= preferences.loggingInterval {
            lastLogged = snapshot.date
            do {
                try await logger.append(snapshot)
            } catch {
                log.error("CSV logging failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: Local fan usage

    private func saveFanUsage() {
        guard fanUsageChanged, !fanUsageLoadFailed else { return }
        fanUsageLastSave = Date()
        do {
            try fanUsageFile.save(fanUsageRecorder.data)
            fanUsageChanged = false
            fanUsageSaveFailed = false
        } catch {
            fanUsageSaveFailed = true
            log.error("Saving local fan usage failed.")
        }
    }

    private func saveBatteryLearning() {
        guard batteryLearningDirty, !batteryLearningLoadFailed else { return }
        batteryLearningLastSaveAttempt = Date()
        do {
            try batteryLearningFile.save(batteryLearningLog)
            batteryLearningDirty = false
            batteryLearningSaveFailed = false
        } catch {
            batteryLearningSaveFailed = true
            log.error("Saving local battery learning failed.")
        }
    }

    // MARK: Insights

    private func updateInsights(with snapshot: HardwareSnapshot) {
        let isThrottling = thermalState == .serious || thermalState == .critical
        if let moment = hotMoments.update(snapshot, isThrottling: isThrottling) {
            liveInsights.add(moment)
            insightsChanged = true
            saveInsights()
        }

        // Watts where the Mac reports them; otherwise how busy the CPU is.
        let load: Double?
        let kind: CoolingLog.LoadKind
        if let watts = snapshot.systemPower {
            load = watts
            kind = .watts
        } else {
            load = CPULoad.current().flatMap { cpuShare.update($0) }
            kind = .cpuShare
        }
        // macOS has the fans whenever MacFan isn't driving them, whatever mode is chosen.
        let controller: CoolingController? = if case .controlling = cooling.state { preferences.cooling.learningController } else { .macOS }
        if let sample = coolingSampler.add(snapshot, load: load, controller: controller) {
            liveInsights.cooling.add(sample, kind: kind)
            coolingLearningRevision &+= 1
            insightsChanged = true
            log.debug("Cooling sample: load \(sample.load, format: .fixed(precision: 1)), rise \(sample.rise, format: .fixed(precision: 1))")
            // A minute's sample isn't worth a disk write; an hour's are.
            if Date().timeIntervalSince(lastInsightsSave) >= 3600 { saveInsights() }
        }
    }

    private func saveInsights() {
        guard insightsChanged else { return }
        do {
            try insightsFile.save(liveInsights)
            insightsChanged = false
            lastInsightsSave = Date()
        } catch {
            log.error("Saving insights failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func clearHotMoments() {
        liveInsights.clearMoments()
        insightsChanged = true
        displayRevision &+= 1
        saveInsights()
    }

    // MARK: Actions

    private(set) var helperOperationActive = false

    func setCoolingMode(_ mode: CoolingMode) {
        guard !helperOperationActive,
              !cooling.helperMaintenanceActive else { return }
        preferences.cooling.mode = allowsFanControl ? mode : .automatic
        refreshNow()
    }

    func installHelperSafely() async {
        guard allowsFanControl,
              !helperOperationActive,
              !cooling.helperMaintenanceActive else { return }

        helperOperationActive = true
        preferences.cooling.mode = .automatic

        defer {
            helperOperationActive = false
            refreshNow()
        }

        await helper.install()

        if helper.isReady {
            cooling.restartStartProtection()
        }
    }

    func uninstallHelperSafely() async {
        guard allowsFanControl,
              !helperOperationActive,
              !cooling.helperMaintenanceActive else { return }

        helperOperationActive = true

        defer { helperOperationActive = false }

        preferences.cooling.mode = .automatic

        guard await cooling.beginHelperMaintenance() else {
            helper.reportMaintenanceFailure(
                preferences.language.text("helper.maintenanceNotConfirmed")
            )
            refreshNow()
            return
        }

        defer {
            cooling.endHelperMaintenance()
            refreshNow()
        }

        await helper.uninstall()
    }

    func setPowerProfilesEnabled(_ enabled: Bool) {
        preferences.powerProfiles.isEnabled = enabled && allowsFanControl
        if preferences.powerProfiles.isEnabled, let isOnBattery {
            setCoolingMode(preferences.powerProfiles.mode(onBattery: isOnBattery))
        }
    }

    func enableAlerts(_ enabled: Bool) async {
        if enabled {
            preferences.alertsEnabled = await alerts.requestAuthorization()
        } else {
            preferences.alertsEnabled = false
        }
    }

    func applyDockIconPreference() {
        windows.update()
    }

    func rediscoverSensors() {
        Task {
            await monitor.discover()
            refreshNow()
        }
    }

    // MARK: Power source

    private func observePowerSource() {
        powerSourceChanged()
        // Fires on every battery percentage change too; `powerSourceChanged` ignores those.
        guard let source = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated { AppModel.shared.powerSourceChanged() }
        }, nil)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceNotification = source
    }

    private func powerSourceChanged() {
        guard let onBattery = PowerSource.isOnBattery(), onBattery != isOnBattery else { return }
        let isLaunch = isOnBattery == nil
        isOnBattery = onBattery
        if preferences.powerProfiles.isEnabled {
            setCoolingMode(preferences.powerProfiles.mode(onBattery: onBattery))
        }
        if !isLaunch {
            Task {
                await monitor.invalidateBattery()
                refreshNow()
            }
        }
    }

    // MARK: System events

    private func observeSystemEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let model = AppModel.shared
                model.fanUsageSuspended = true
                model.fanUsageGeneration &+= 1
                model.fanUsageRecorder.breakSequence()
                model.liveHistory.resetFanRPMTracking()
                model.windows.recordDiagnostic("System will sleep")
                if model.allowsFanControl { Task { await model.cooling.suspend() } }
                model.saveFanUsage()
                model.saveBatteryLearning()
            }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let model = AppModel.shared
                model.fanUsageGeneration &+= 1
                model.fanUsageRecorder.breakSequence()
                model.liveHistory.resetFanRPMTracking()
                model.fanUsageSuspended = false
                model.windows.recordDiagnostic("System did wake")
                if model.allowsFanControl { model.cooling.resume() }
                model.refreshNow()
            }
        })
        // Shorten an idle monitoring wait when macOS reports a thermal-state change.
        observers.append(NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let model = AppModel.shared
                if !model.allowsFanControl { model.refreshNow() }
            }
        })
        // Picks up approval in System Settings → Login Items as soon as the user comes back.
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let model = AppModel.shared
                model.windows.recordDiagnostic("Application became active")
                if model.allowsFanControl { Task { await model.helper.refresh() } }
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                AppModel.shared.windows.recordDiagnostic("Application resigned active")
            }
        })
    }
}

struct MenuBarContent: Equatable {
    let symbol: String
    let text: String?
}

// MARK: - Diagnostics

extension AppModel {
    /// Everything `DiagnosticsReport` can't find out alone: MacFan's own state and recent log.
    func diagnosticsReport() async -> String {
        let cooling = preferences.cooling
        let profiles = preferences.powerProfiles
        var details: [DiagnosticsReport.Detail] = [
            ("Helper", String(describing: helper.status)),
            ("Fan control", self.cooling.state.logDescription),
            ("Cooling mode", cooling.mode.rawValue),
            ("Curve", cooling.preset == .custom
                ? "custom: " + cooling.customCurve.points.map { "\(Int($0.temperature))°=\(Int(($0.speed * 100).rounded()))%" }.joined(separator: " ")
                : cooling.preset.rawValue),
            ("Follows", String(describing: cooling.source)),
            ("Fixed speed", "\(Int((cooling.fixedSpeed * 100).rounded()))%"),
            ("Power profiles", profiles.isEnabled ? "battery \(profiles.onBattery.rawValue), adapter \(profiles.onAdapter.rawValue)" : "off"),
            ("Base update interval", "\(preferences.refreshInterval) s"),
            ("Effective monitoring interval", "\(monitoringInterval) s"),
        ]
        if let error = helper.lastError { details.append(("Helper error", Self.redacted(error))) }
        return await DiagnosticsReport.make(monitor: monitor, appVersion: "\(updates.currentVersion)", details: details, log: Self.recentLog() + windows.diagnosticLines)
    }

    /// MacFan's own log from the last two hours, with the home folder and user name hidden.
    private static func recentLog() -> [String] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return [] }
        let since = store.position(date: Date().addingTimeInterval(-2 * 3600))
        let predicate = NSPredicate(format: "subsystem == %@", "io.github.richardborrmann-pixel.MacFanAdaptive")
        guard let entries = try? store.getEntries(at: since, matching: predicate) else { return [] }
        let time = Date.FormatStyle().hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)
        let lines = entries.compactMap { $0 as? OSLogEntryLog }.map { entry in
            "\(entry.date.formatted(time)) [\(entry.category)] \(redacted(entry.composedMessage))"
        }
        return Array(lines.suffix(300))
    }

    private static func redacted(_ text: String) -> String {
        text.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            .replacingOccurrences(of: NSUserName(), with: "<user>")
    }
}

extension FanControlEngine.State {
    /// Without the speed, so it only changes when the state does.
    var logDescription: String {
        switch self {
        case .system: "macOS in control"
        case .emergency: "macOS in control (part critically hot)"
        case .noData: "macOS in control (no temperature data)"
        case .controlling: "MacFan in control"
        case .needsHelper: "waiting for the helper"
        case .failed(let message): "failed: \(message)"
        }
    }
}

import AppKit
import MacFanCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label(preferences.language.text("general"), systemImage: "gearshape") }
            AlertSettings()
                .tabItem { Label(preferences.language.text("alerts"), systemImage: "bell") }
            LoggingSettings()
                .tabItem { Label(preferences.language.text("logging"), systemImage: "doc.text") }
            if model.allowsFanControl {
                HelperSettings()
                    .tabItem { Label(preferences.language.text("helper"), systemImage: "lock.shield") }
            }
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @LegacyState private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var preferences = preferences

        Form {
            Section {
                Picker(preferences.language.text("language"), selection: $preferences.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language == .system ? preferences.language.text("system") : language.nativeName)
                            .tag(language)
                    }
                }
            } footer: {
                Text(preferences.language.text("partial"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle(preferences.language.text("login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle(preferences.language.text("dock"), isOn: $preferences.showsDockIcon)
                    .onChange(of: preferences.showsDockIcon) { model.applyDockIconPreference() }
                Toggle(preferences.language.text("selva.animation"), isOn: $preferences.selvaAnimationsEnabled)
                Picker(preferences.language.text("batteryLearning.motif"), selection: $preferences.batterySelvaArtwork) {
                    ForEach(SelvaArtwork.batteryChoices, id: \.self) { artwork in
                        Text(preferences.language.text(artwork.labelKey)).tag(artwork)
                    }
                }
            }

            Section {
                Picker(preferences.language.text("temperature"), selection: $preferences.unit) {
                    Text(preferences.language.text("Celsius")).tag(TemperatureUnit.celsius)
                    Text(preferences.language.text("Fahrenheit")).tag(TemperatureUnit.fahrenheit)
                }
                Picker(preferences.language.text("menubar"), selection: $preferences.menuBarDisplay) {
                    Text(preferences.language.text("temperature")).tag(MenuBarDisplay.temperature)
                    Text(preferences.language.text("fanSpeed")).tag(MenuBarDisplay.fanSpeed)
                    Text(preferences.language.text("both")).tag(MenuBarDisplay.both)
                    Text(preferences.language.text("icon")).tag(MenuBarDisplay.iconOnly)
                }
                LabeledContent(preferences.language.text("sensor")) {
                    HStack {
                        Text(menuBarSensorName).foregroundStyle(.secondary)
                        if preferences.menuBarSensorID != nil {
                            Button(preferences.language.text("reset")) { preferences.menuBarSensorID = nil }
                        }
                    }
                }
            } footer: {
                Text(preferences.language.text("Anderen Sensor per Rechtsklick in der Sensoransicht auswählen."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if model.updates.isAvailable {
                UpdateSettings(updates: model.updates)
            }

            Section {
                Picker(preferences.language.text("refresh"), selection: $preferences.refreshInterval) {
                    Text(preferences.language.text("second1")).tag(1.0)
                    Text(preferences.language.text("second2")).tag(2.0)
                    Text(preferences.language.text("second5")).tag(5.0)
                }
                .onChange(of: preferences.refreshInterval) { model.refreshNow() }
                Button(preferences.language.text("rediscover")) { model.rediscoverSensors() }
            } footer: {
                Text(preferences.language.text("monitoring.cadenceNote"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent(preferences.language.text("Problem festgestellt?")) {
                    HStack {
                        Button(preferences.language.text("Diagnosedaten exportieren …")) { Task { await DiagnosticsExporter.export(from: model) } }
                        Link(preferences.language.text("Problem melden"), destination: AppLinks.newIssue)
                    }
                }
                LabeledContent(preferences.language.text("MacFan ist kostenlos und quelloffen")) {
                    Link(destination: AppLinks.repository) {
                        Label(preferences.language.text("Stern auf GitHub vergeben"), systemImage: "star")
                    }
                }
            } footer: {
                Text(preferences.language.text("Diagnostics describe your Mac's sensors and fans for a bug report. They have no serial number, user name or list of apps. A star helps other Mac owners find MacFan."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var menuBarSensorName: String {
        guard let id = preferences.menuBarSensorID else { return preferences.language.text("hottest") }
        return model.snapshot.reading(id: id).map { preferences.language.sensorName($0.sensor.name) } ?? id
    }
}

private struct UpdateSettings: View {
    @Environment(Preferences.self) private var preferences
    @Bindable var updates: UpdateManager

    var body: some View {
        Section {
            Toggle(preferences.language.text("Automatisch nach Updates suchen"), isOn: $updates.automaticallyChecksForUpdates)
                .disabled(updates.isLocalSparkleTest)
            LabeledContent(preferences.language.uiFormat("settings.version", updates.currentVersion)) {
                Button(preferences.language.text("Jetzt prüfen")) { updates.checkForUpdates() }
                    .disabled(!updates.canCheckForUpdates)
            }
            if updates.usesSparkle {
                Text(preferences.language.text(updates.isLocalSparkleTest ? "update.sparkleTest" : "update.sparkleReady"))
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    if updates.checking { ProgressView().controlSize(.small) }
                    Text(preferences.language.text(updates.statusKey))
                    Spacer()
                    if let version = updates.availableVersion, let url = updates.releaseURL {
                        Link(version.display, destination: url)
                    }
                }
            }
        } footer: {
            Text(preferences.language.text(updates.usesSparkle ? "update.sparkleFooter" : "update.footer"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

private struct AlertSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences

        Form {
            Section {
                Toggle(preferences.language.text("Bei hohen Temperaturen benachrichtigen"), isOn: Binding(
                    get: { preferences.alertsEnabled },
                    set: { enabled in Task { await model.enableAlerts(enabled) } }
                ))
            } footer: {
                Text(preferences.language.text("Warnungen erfolgen nach 30 Sekunden erhöhter Temperatur und höchstens alle 15 Minuten."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(preferences.language.text("CPU und GPU")) {
                LabeledContent(preferences.language.text("Warnung ab")) {
                    Stepper(value: $preferences.alertThreshold, in: 70...105, step: 1) {
                        Text(preferences.unit.format(preferences.alertThreshold, showsUnit: true)).monospacedDigit()
                    }
                }
            }
            .disabled(!preferences.alertsEnabled)

            Section(preferences.language.text("Akku")) {
                LabeledContent(preferences.language.text("Warnung ab"), value: preferences.unit.format(SensorCategory.battery.thresholds.hot, showsUnit: true))
            }
            .disabled(!preferences.alertsEnabled)
        }
        .formStyle(.grouped)
    }
}

private struct LoggingSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences

        Form {
            Section {
                Toggle(preferences.language.text("Temperaturen und Lüfterdrehzahlen protokollieren"), isOn: $preferences.loggingEnabled)
                Picker(preferences.language.text("Intervall"), selection: $preferences.loggingInterval) {
                    Text(preferences.language.text("5 seconds")).tag(5.0)
                    Text(preferences.language.text("10 seconds")).tag(10.0)
                    Text(preferences.language.text("1 minute")).tag(60.0)
                }
                .disabled(!preferences.loggingEnabled)
            } footer: {
                Text(preferences.language.text("Eine CSV-Datei pro Tag für Numbers oder Excel. Die Protokolle bleiben auf diesem Mac."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button(preferences.language.text("Protokolle im Finder anzeigen")) {
                    try? FileManager.default.createDirectory(at: model.logDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(model.logDirectory)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct HelperSettings: View {
    @Environment(Preferences.self) private var preferences
    @Environment(AppModel.self) private var model
    @LegacyState private var isWorking = false

    var body: some View {
        Form {
            Section {
                LabeledContent(preferences.language.text("Status")) {
                    Label(statusText, systemImage: model.helper.isReady ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(model.helper.isReady ? .green : .secondary)
                }
            } footer: {
                Text(preferences.language.text("The helper is only needed to change fan speeds. It runs as root, accepts commands only from MacFan, and returns the fans to macOS if MacFan quits or stops responding."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    if !model.allowsFanControl {
                        Text(model.preferences.language.text("monitoringOnly"))
                    } else if model.helper.isReady {
                        Button(preferences.language.text("Hilfsdienst deinstallieren"), role: .destructive) { run { await model.uninstallHelperSafely() } }
                    } else if model.helper.status == .requiresApproval {
                        Button(preferences.language.text("Anmeldeobjekte öffnen …")) { model.helper.openLoginItemsSettings() }
                    } else if model.helper.status == .staleAfterUpdate ||
                        model.helper.status == .outdated {
                        Button(preferences.language.text("fan.restart")) {
                            model.helper.requestRestart()
                        }
                    } else {
                        Button(preferences.language.text("Hilfsdienst installieren")) {
                            run { await model.installHelperSafely() }
                        }
                    }
                    if isWorking { ProgressView().controlSize(.small) }
                }
                .disabled(model.helperOperationActive)

                if let error = model.helper.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .task { await model.helper.refresh() }
    }

    private var statusText: String {
        switch model.helper.status {
        case .unknown: preferences.language.text("Wird geprüft …")
        case .notInstalled: preferences.language.text("Nicht installiert")
        case .requiresApproval: preferences.language.text("Warte auf Freigabe")
        case .ready: preferences.language.text("Installiert und aktiv")
        case .outdated: preferences.language.text("Aktualisierung erforderlich")
        case .staleAfterUpdate: preferences.language.text("Zurücksetzen nach Update erforderlich")
        case .unavailable: preferences.language.text("Keine Antwort")
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        isWorking = true
        Task {
            await work()
            isWorking = false
        }
    }
}

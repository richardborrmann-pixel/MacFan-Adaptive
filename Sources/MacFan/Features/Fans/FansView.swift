import MacFanCore
import SwiftUI

struct FansView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                if model.snapshot.fans.isEmpty && model.hasStarted {
                    ContentUnavailableView(
                        model.preferences.language.text(model.snapshot.isConfirmedFanless ? "Dieser Mac besitzt keine Lüfter" : "hardware.fanUnavailable"),
                        systemImage: model.snapshot.isConfirmedFanless ? "fan.slash" : "exclamationmark.triangle",
                        description: Text(model.preferences.language.text(model.snapshot.isConfirmedFanless ? "fan.passive" : "hardware.fanUnavailableDetail"))
                    )
                    .padding(.top, Theme.Spacing.xxl)
                } else {
                    if model.allowsFanControl {
                        ModePicker()
                        CoolingStatusBanner()
                        if !model.helper.isReady {
                            HelperSetupCard()
                        }
                        ModeDetail()
                        if model.snapshot.battery != nil {
                            PowerProfilesCard()
                        }
                        SafetyFootnote()
                    } else {
                        Label(model.preferences.language.text("monitoringOnly"), systemImage: "lock.shield")
                            .foregroundStyle(.secondary)
                    }

                    LiveFansSection()

                    if model.hasStarted && model.snapshot.hasIncompleteFanReadings {
                        Label(model.preferences.language.text("hardware.fanUnavailableDetail"), systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    }

                    if model.allowsFanControl {
                        ProfilePreviewCard()
                    }

                    if !model.snapshot.fans.isEmpty {
                        FanLearningCard()
                        FanUsageCard()
                    }
                }
            }
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(model.preferences.language.text("Lüfter"))
        .task { if model.allowsFanControl { await model.helper.refresh() } }
    }
}

// MARK: - Live fans

private struct LiveFansSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.showDetail) private var showDetail
    @LegacyState private var windowVisible = false

    var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(
                    .flexible(minimum: 0),
                    spacing: Theme.Spacing.l
                ),
                count: max(1, min(2, model.snapshot.fans.count))
            ),
            spacing: Theme.Spacing.l
        ) {
            ForEach(model.snapshot.fans) { fan in
                Button { showDetail(.fan(index: fan.index)) } label: { card(for: fan) }
                    .buttonStyle(PressableButtonStyle())
                    .help(model.preferences.language.text("Verlauf anzeigen"))
            }
        }
        .whileVisible {
            guard !Task.isCancelled else { return }
            windowVisible = true
            defer { windowVisible = false }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private func card(for fan: FanStatus) -> some View {
        let language = model.preferences.language
        let validLimits = fan.hasKnownLimits && fan.minimumRPM.isFinite &&
            fan.maximumRPM.isFinite && fan.maximumRPM > 0 && fan.maximumRPM < 100_000 &&
            fan.minimumRPM >= 0 && fan.minimumRPM <= fan.maximumRPM
        let rpmValid = fan.currentRPM.isFinite && fan.currentRPM >= 0 && fan.currentRPM < 100_000
        return Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(alignment: .top) {
                    Text(language.uiFormat("ui.fan", language.number(fan.index + 1)))
                        .font(.headline)
                    Spacer(minLength: 0)
                    Text(language.text(!rpmValid ? "fanTracking.unavailable" : fan.currentRPM == 0 ? "ui.stopped" : "fanTracking.running"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: Theme.Spacing.s) {
                    TechnicalFanGauge(load: validLimits && rpmValid ? fan.load : 0,
                                      running: rpmValid && fan.currentRPM > 0,
                                      windowVisible: windowVisible)
                        .frame(width: 144, height: 144)
                    if rpmValid {
                        RPMText(rpm: fan.currentRPM, font: .largeTitle.weight(.semibold))
                    } else {
                        Text("—").font(.largeTitle.weight(.semibold))
                    }
                    if let target = fan.targetRPM, target.isFinite, target >= 0, target < 100_000 {
                        Text(language.uiFormat("ui.target", language.number(Int(target.rounded()))))
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text(language.text("fanTracking.noTarget"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                if validLimits && rpmValid {
                    ProgressView(value: fan.load)
                        .progressViewStyle(.linear)
                        .accessibilityLabel(Text(language.text("fanTracking.relativeSpeed")))
                    HStack {
                        Text(language.uiFormat("ui.rpm", "0"))
                        Spacer()
                        Text(language.uiFormat("ui.rpm", language.number(Int(fan.maximumRPM.rounded()))))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                if validLimits {
                    Text(language.uiFormat("ui.range", language.number(Int(fan.minimumRPM.rounded())), language.number(Int(fan.maximumRPM.rounded()))))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                FanTrackingRows(fan: fan, spanRPM: model.history.fanObservedSpanRPM(index: fan.index),
                                settling: model.history.fanRPMIsSettling(index: fan.index))
                Divider()
                Text(language.text(fan.isManual ? "ui.manual" : "ui.auto"))
                    .font(.callout).foregroundStyle(fan.isManual ? Color.orange : Color.secondary)
                Sparkline(values: model.history.values(for: HistoryStore.key(forFan: fan.index)), minimumSpan: 500)
                    .frame(height: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Passive fan telemetry

private struct FanTrackingRows: View {
    @Environment(AppModel.self) private var model
    let fan: FanStatus
    let spanRPM: Double?
    let settling: Bool

    var body: some View {
        let language = model.preferences.language
        let deviation = FanRPMDeviation(fan: fan)
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(language.text("fanTracking.deviationLabel"))
                    .font(.caption).foregroundStyle(.secondary)
                if let deviation {
                    let rpm = deviation.rpm.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(language.locale))
                    let percent = deviation.fraction.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always(includingZero: false)).locale(language.locale))
                    Text(language.uiFormat("ui.rpm", rpm)).font(.title3.weight(.semibold))
                    Text(percent).font(.caption).foregroundStyle(.secondary)
                } else if fan.targetRPM == 0, fan.currentRPM.isFinite, fan.currentRPM >= 0, fan.currentRPM < 100_000 {
                    Text(language.uiFormat("ui.rpm", fan.currentRPM.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(language.locale))))
                        .font(.title3.weight(.semibold))
                    Text(language.text("fanTracking.zeroTarget")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(language.text("fanTracking.noTarget")).font(.callout).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(language.text("fanTracking.spanLabel"))
                    .font(.caption).foregroundStyle(.secondary)
                if fan.currentRPM == 0, fan.targetRPM == 0 {
                    Text(language.text("fanTracking.inactive")).font(.callout)
                } else if deviation == nil {
                    Text(language.text("fanTracking.unavailable")).font(.callout).foregroundStyle(.secondary)
                } else if fan.currentRPM == 0 {
                    Text(language.text("fanTracking.awaitingRotation")).font(.callout)
                } else if settling {
                    Text(language.text("fanTracking.settling")).font(.callout)
                    Text(language.text("fanTracking.settlingDetail"))
                        .font(.caption).foregroundStyle(.secondary)
                } else if let spanRPM {
                    Text(language.uiFormat("ui.rpm", spanRPM.formatted(.number.precision(.fractionLength(0)).locale(language.locale))))
                        .font(.title3.weight(.semibold))
                } else {
                    Text(language.text("fanTracking.waiting")).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .help(language.text("fanTracking.detail"))
    }
}

// MARK: - Mode picker

private struct ModePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .center) {
                SectionTitle(title: LocalizedStringKey(model.preferences.language.text("Lüfterregelung")))

                if model.helper.isReady {
                    Label(
                        model.preferences.language.text("Installiert und aktiv"),
                        systemImage: "checkmark.shield.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Four equal columns keep the choices visually equal; none is buried on a second row.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.m), count: 4), spacing: Theme.Spacing.m) {
                ForEach(CoolingMode.allCases, id: \.self) { mode in
                    ModeCard(mode: mode, isSelected: model.preferences.cooling.mode == mode) {
                        model.setCoolingMode(mode)
                    }
                }
            }
        }
    }
}

private struct ModeCard: View {
    let mode: CoolingMode
    let isSelected: Bool
    let action: () -> Void
    @Environment(AppModel.self) private var model

    private var isAdaptive: Bool {
        mode == .curve && model.preferences.cooling.source == .imacProComponents
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Image(systemName: mode.symbol)
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(height: 28)
                Group {
                    if isAdaptive { Text(model.preferences.language.text("Adaptive Lüfterregelung")) }
                    else { Text(mode.localizedTitle(model.preferences.language)) }
                }
                .font(.headline)
                Group {
                    if isAdaptive { Text(model.preferences.language.text("Apple-Automatik mit zusätzlicher Komponentenkühlung.")) }
                    else { Text(mode.localizedSubtitle(model.preferences.language)) }
                }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .padding(Theme.Spacing.l)
            .background {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.1)) : AnyShapeStyle(.background.secondary))
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator.opacity(0.6)),
                                  lineWidth: isSelected ? 2 : 0.5)
            }
            .contentShape(.rect(cornerRadius: Theme.Radius.card))
        }
        .buttonStyle(PressableButtonStyle())
        .fluidAnimation(value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Status

/// Explains, in plain words, whenever MacFan isn't doing what the selected mode says.
private struct CoolingStatusBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let content {
            Card {
                Label {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(content.title).font(.headline)
                        Text(content.detail)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } icon: {
                    Image(systemName: content.symbol)
                        .foregroundStyle(content.tint)
                }
            }
            .transition(.opacity)
        }
    }

    private var content: (title: String, detail: String, symbol: String, tint: Color)? {
        let settings = model.preferences.cooling
        let adaptive = settings.mode == .curve && settings.source == .imacProComponents
        let fans = model.snapshot.fans
        let complete = fans.count == 2 && Set(fans.map(\.index)) == Set([0, 1])
        let allAuto = complete && fans.allSatisfy { !$0.isManual }
        let allManual = complete && fans.allSatisfy { $0.isManual }
        switch model.cooling.state {
        case .emergency:
            return (model.preferences.language.text("Sicherheitsrückgabe an macOS"),
                    model.preferences.language.text("Kritischer Temperaturwert erkannt. Die Regelung wurde an macOS zurückgegeben. Die Lüfterkarten zeigen die zuletzt gemessenen Modi."),
                    "flame", .orange)
        case .noData:
            return (model.preferences.language.text("Sicherheitsrückgabe – Messdaten"),
                    model.preferences.language.text("Erforderliche Messdaten, Lüftergrenzen oder Profilvoraussetzungen fehlen. Die individuelle Regelung bleibt aus."),
                    "thermometer.medium.slash", .orange)
        case .failed(let message):
            return (model.preferences.language.text("Fehlersperre der Lüftersteuerung"),
                    message + " — " + model.preferences.language.text("fan.lockoutDetail"),
                    "exclamationmark.triangle.fill", .red)
        case .needsHelper:
            return (model.preferences.language.text("Hilfsdienst nicht bereit"),
                    model.preferences.language.text("Die Steuerung oder Rückgabe konnte nicht bestätigt werden. Bitte die gemessenen Lüftermodi prüfen."),
                    "lock.shield", .orange)
        case .system:
            if !model.hasStarted || !complete {
                return (model.preferences.language.text("Warte auf Lüfterdaten"), model.preferences.language.text("Noch keine vollständige Messung verfügbar."), "clock", .secondary)
            }
            guard allAuto else {
                return (model.preferences.language.text("Apple-Automatik – Bestätigung ausstehend"), model.preferences.language.text("Die letzte Messung zeigt noch einen manuellen Lüftermodus. Bitte die nächste Messung abwarten."), "clock", .orange)
            }
            if model.cooling.startProtectionRemaining > 0 {
                let seconds = model.cooling.startProtectionRemaining
                return (model.preferences.language.text("ui.startProtection"), model.preferences.language.uiFormat("ui.startProtectionDetail", model.preferences.language.number(seconds)), "shield.checkered", .green)
            }
            if adaptive {
                if model.helper.isReady, let seconds = model.cooling.adaptiveWaitingSeconds {
                    return (model.preferences.language.text("Adaptiv – Kühlbedarf erkannt"), model.preferences.language.uiFormat("fan.waitDetail", model.preferences.language.number(seconds)), "timer", .orange)
                }
                return (model.preferences.language.text("Adaptiv – Apple-Automatik"), model.preferences.language.text("Komponentenüberwachung aktiv. MacFan übernimmt nur bei erfüllten Eingriffsbedingungen."), "checkmark.shield", .green)
            }
            return (model.preferences.language.text("Apple-Automatik"), model.preferences.language.text("Beide Lüfter wurden zuletzt im Automatikmodus gemessen."), "checkmark.shield", .green)
        case .controlling:
            if !allManual {
                return (model.preferences.language.text("Manuelle Regelung – Bestätigung ausstehend"), model.preferences.language.text("Die Steuerbefehle wurden bestätigt. Der gemessene Lüftermodus wird bei der nächsten Messung aktualisiert."), "clock", .orange)
            }
            if adaptive {
                return (model.preferences.language.text("Adaptiv – MacFan aktiv"), model.preferences.language.text("Individuelle Komponentenregelung aktiv. Bei Abkühlung oder zur erneuten Prüfung der Apple-Regelung erfolgt die Rückgabe."), "fan", .blue)
            }
            return (model.preferences.language.text("MacFan – manuelle Regelung"), model.preferences.language.text("Beide Lüfter wurden zuletzt im manuellen Modus gemessen."), "fan", .blue)
        }
    }
}

// MARK: - Helper setup

private struct HelperSetupCard: View {
    @Environment(AppModel.self) private var model
    @LegacyState private var isWorking = false

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: Theme.Spacing.l) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(title).font(.headline)
                    Text(model.preferences.language.text("fan.helperIntro"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if model.helper.status == .staleAfterUpdate ||
                        model.helper.status == .outdated {
                        Text(model.preferences.language.text("fan.helperMismatch"))
                            .font(.callout)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if case .unavailable(let message) = model.helper.status {
                        Text(message).font(.callout).foregroundStyle(.orange)
                    }
                    if let error = model.helper.lastError {
                        Text(error).font(.callout).foregroundStyle(.red)
                    }

                    HStack {
                        Button(action: primaryAction) {
                            Text(buttonTitle)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isWorking || model.helperOperationActive)

                        if isWorking {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .padding(.top, Theme.Spacing.xs)
                }
            }
        }
    }

    private var title: String {
        switch model.helper.status {
        case .requiresApproval: model.preferences.language.text("fan.helperApprove")
        case .outdated: model.preferences.language.text("fan.helperUpdate")
        case .staleAfterUpdate: model.preferences.language.text("fan.helperFinish")
        default: model.preferences.language.text("fan.helperSetup")
        }
    }

    private var buttonTitle: String {
        switch model.helper.status {
        case .requiresApproval: model.preferences.language.text("fan.helperLogin")
        case .outdated: model.preferences.language.text("fan.restart")
        case .staleAfterUpdate: model.preferences.language.text("fan.restart")
        case .unavailable: model.preferences.language.text("fan.helperRetry")
        default: model.preferences.language.text("Hilfsdienst installieren")
        }
    }

    private func primaryAction() {
        if model.helper.status == .requiresApproval {
            model.helper.openLoginItemsSettings()
            return
        }
        if model.helper.status == .staleAfterUpdate ||
            model.helper.status == .outdated {
            model.helper.requestRestart()
            return
        }
        run { await model.installHelperSafely() }
    }

    private func run(_ work: @escaping () async -> Void) {
        isWorking = true
        Task {
            await work()
            isWorking = false
            model.refreshNow()
        }
    }
}

// MARK: - Mode detail

private struct ModeDetail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.preferences.cooling.mode {
        case .automatic:
            EmptyView()
        case .curve:
            CurveSettings()
        case .fixed:
            FixedSpeedSettings()
        case .max:
            Card {
                Label(model.preferences.language.text("fan.maxRequested"),
                      systemImage: "speaker.wave.3")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct CurveSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences

        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                HStack(alignment: .firstTextBaseline) {
                    if preferences.cooling.source == .imacProComponents && preferences.cooling.preset == .custom {
                        Button(model.preferences.language.text("Leise auswählen")) {
                            preferences.cooling.preset = .quiet
                            model.refreshNow()
                        }
                        .help(model.preferences.language.text("curve.noCustom"))
                    } else {
                        Picker(model.preferences.language.text("Lüfterkurve"), selection: $preferences.cooling.preset) {
                            ForEach(availablePresets, id: \.self) { preset in
                                Text(preset.localizedTitle(model.preferences.language)).tag(preset)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 360)
                    }

                    Spacer()

                    SourcePicker()
                }

                if preferences.cooling.source == .imacProComponents {
                    ComponentDetailsView()
                } else {
                    CurveEditor(
                        curve: curveBinding,
                        liveTemperature: model.cooling.curveTemperature
                            ?? preferences.cooling.source.temperature(in: model.snapshot),
                        onBeginEditing: beginCustomEditing
                    )
                    .frame(height: 280)
    
                    Text(liveSummary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
    
                    // Always offered: it's how keyboard and VoiceOver users shape the curve.
                    // Editing a preset here turns it into a custom curve, as dragging does.
                    DisclosureGroup(model.preferences.language.text("Exakte Werte")) {
                        CurvePointsEditor(curve: curveBinding)
                            .padding(.top, Theme.Spacing.s)
                    }
                }

            }
        }
    }

    private var availablePresets: [CurvePreset] {
        preferences.cooling.source == .imacProComponents
            ? [.quiet, .balanced, .performance]
            : CurvePreset.allCases
    }

    /// Edits go to the custom curve; the preset curves are fixed.
    private var curveBinding: Binding<FanCurve> {
        Binding {
            preferences.cooling.activeCurve
        } set: { newValue in
            preferences.cooling.customCurve = newValue
            preferences.cooling.preset = .custom
        }
    }

    private func beginCustomEditing() {
        if preferences.cooling.preset != .custom {
            preferences.cooling.customCurve = preferences.cooling.activeCurve
            preferences.cooling.preset = .custom
        }
    }

    private var liveSummary: String {
        let settings = preferences.cooling
        guard let temperature = model.cooling.curveTemperature ?? settings.source.temperature(in: model.snapshot) else {
            return model.preferences.language.text("Warte auf Temperaturmesswert …")
        }
        let speed = settings.activeCurve.speed(at: temperature)
        let percent = Int((speed * 100).rounded())
        let degrees = preferences.unit.format(temperature)
        if let fan = model.snapshot.fans.first {
            let rpm = Int(fan.rpm(forSpeed: speed).rounded()).formatted()
            return String(localized: "Bei \(degrees): \(percent)% Lüfterleistung (ca. \(rpm) U/min).")
        }
        return String(localized: "Bei \(degrees): \(percent)% Lüfterleistung.")
    }
}

private struct SourcePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    var body: some View {

        Picker(model.preferences.language.text("Temperaturquelle"), selection: Binding(
            get: { preferences.cooling.source },
            set: { source in
                var settings = preferences.cooling
                settings.source = source
                if source == .imacProComponents && settings.preset == .custom {
                    settings.preset = .quiet
                }
                preferences.cooling = settings
                model.refreshNow()
            }
        )) {
            Text(TemperatureSource.imacProComponents.localizedTitle(model.preferences.language)).tag(TemperatureSource.imacProComponents)
            Text(TemperatureSource.hottestCPU.localizedTitle(model.preferences.language)).tag(TemperatureSource.hottestCPU)
            Text(TemperatureSource.hottestGPU.localizedTitle(model.preferences.language)).tag(TemperatureSource.hottestGPU)
            Text(TemperatureSource.hottestOverall.localizedTitle(model.preferences.language)).tag(TemperatureSource.hottestOverall)
            if case .sensor(let id) = preferences.cooling.source {
                Divider()
                Text(model.snapshot.reading(id: id)?.sensor.name ?? id).tag(preferences.cooling.source)
            }
        }
        .fixedSize()
        .help(model.preferences.language.text("curve.sourceHelp"))
    }
}

/// Keyboard-friendly, precise editing — the same model as dragging.
private struct CurvePointsEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var curve: FanCurve
    @Environment(Preferences.self) private var preferences

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.xl, verticalSpacing: Theme.Spacing.s) {
            GridRow {
                Text(model.preferences.language.text("Punkt")).foregroundStyle(.secondary)
                Text(model.preferences.language.text("Temperatur")).foregroundStyle(.secondary)
                Text(model.preferences.language.text("Lüfterdrehzahl")).foregroundStyle(.secondary)
            }
            .font(.caption)

            ForEach(curve.points.indices, id: \.self) { index in
                let point = curve.points[index]
                GridRow {
                    Text("\(index + 1)").monospacedDigit()
                    Stepper(value: temperatureBinding(index), step: 1) {
                        Text(preferences.unit.format(point.temperature)).monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                    }
                    .accessibilityLabel(Text(preferences.language.uiFormat("curve.pointTemp", preferences.language.number(index + 1))))
                    .accessibilityValue(Text(preferences.unit.format(point.temperature)))
                    Stepper(value: speedBinding(index), in: 0...1, step: 0.05) {
                        Text(preferences.language.percent(point.speed)).monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                    }
                    .accessibilityLabel(Text(preferences.language.uiFormat("curve.pointSpeed", preferences.language.number(index + 1))))
                    .accessibilityValue(Text(preferences.language.percent(point.speed)))
                }
            }
        }
    }

    private func temperatureBinding(_ index: Int) -> Binding<Double> {
        Binding {
            curve.points[index].temperature
        } set: { value in
            curve.move(pointAt: index, to: CurvePoint(temperature: value, speed: curve.points[index].speed))
        }
    }

    private func speedBinding(_ index: Int) -> Binding<Double> {
        Binding {
            curve.points[index].speed
        } set: { value in
            curve.move(pointAt: index, to: CurvePoint(temperature: curve.points[index].temperature, speed: value))
        }
    }
}

private struct FixedSpeedSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences

        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.preferences.language.text("Drehzahl")).font(.headline)
                    Spacer()
                    Text(preferences.language.percent(preferences.cooling.fixedSpeed))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: preferences.cooling.fixedSpeed))
                }

                Slider(value: $preferences.cooling.fixedSpeed, in: 0...1) {
                    Text(model.preferences.language.text("Drehzahl"))
                } minimumValueLabel: {
                    Image(systemName: "tortoise").accessibilityHidden(true)
                } maximumValueLabel: {
                    Image(systemName: "hare").accessibilityHidden(true)
                } onEditingChanged: { editing in
                    if !editing { model.refreshNow() }
                }
                .labelsHidden()
                .accessibilityValue(Text(preferences.language.percent(preferences.cooling.fixedSpeed)))

                if !model.snapshot.fans.isEmpty {
                    Text(rpmSummary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }

    private var rpmSummary: String {
        model.snapshot.fans
            .map { "Lüfter \($0.index + 1): \(Int($0.rpm(forSpeed: preferences.cooling.fixedSpeed).rounded()).formatted()) U/min" }
            .joined(separator: " · ")
    }
}

// MARK: - Power profiles

/// Quiet on battery, more cooling when plugged in — without having to remember to switch.
private struct PowerProfilesCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences

        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Toggle(isOn: Binding(get: { preferences.powerProfiles.isEnabled },
                                     set: { model.setPowerProfilesEnabled($0) })) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(model.preferences.language.text("fan.powerSwitch")).font(.headline)
                        Text(model.preferences.language.text("fan.powerManual"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)

                if preferences.powerProfiles.isEnabled {
                    HStack(spacing: Theme.Spacing.xl) {
                        Picker(selection: $preferences.powerProfiles.onBattery) {
                            modes
                        } label: {
                            Label(model.preferences.language.text("Akkubetrieb"), systemImage: "battery.75percent")
                        }
                        Picker(selection: $preferences.powerProfiles.onAdapter) {
                            modes
                        } label: {
                            Label(model.preferences.language.text("Netzbetrieb"), systemImage: "powerplug")
                        }
                    }
                    .fixedSize()
                }
            }
        }
    }

    private var modes: some View {
        ForEach(CoolingMode.allCases, id: \.self) { mode in
            Text(mode.localizedTitle(model.preferences.language)).tag(mode)
        }
    }
}

private struct SafetyFootnote: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Label {
            Text(model.preferences.language.text("fan.safetyFootnote"))
        } icon: {
            Image(systemName: "checkmark.shield")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}


// MARK: - iMac Pro profile preview

private struct ProfilePreviewCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text(model.preferences.language.text("fan.previewTitle"))
                    .font(.headline)

                Label(
                    model.preferences.language.text("fan.previewOnly"),
                    systemImage: "chart.bar"
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                if let fan = model.snapshot.fans.first {
                    previewRow(
                        model.preferences.language.text("fan.measuredRPM"),
                        rpm: fan.currentRPM,
                        maximum: fan.maximumRPM,
                        tint: .green
                    )

                    Divider()

                    ForEach(
                        [CurvePreset.quiet, .balanced, .performance],
                        id: \.self
                    ) { preset in
                        if let speed = preview(preset),
                           fan.hasKnownLimits {
                            previewRow(
                                profileName(preset),
                                rpm: fan.rpm(forSpeed: speed),
                                maximum: fan.maximumRPM,
                                tint: profileColor(preset)
                            )
                        } else {
                            Text(profileName(preset) + ": Keine Messdaten")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(model.preferences.language.text("Keine Lüfterdaten verfügbar"))
                        .foregroundStyle(.secondary)
                }

                Text(model.preferences.language.text("fan.previewDetail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func preview(_ preset: CurvePreset) -> Double? {
        var settings = model.preferences.cooling
        settings.preset = preset

        return ComponentCurves.preview(
            settings: settings,
            snapshot: model.snapshot
        )
    }

    private func profileName(_ preset: CurvePreset) -> String {
        preset.localizedTitle(model.preferences.language)
    }

    private func profileColor(_ preset: CurvePreset) -> Color {
        switch preset {
        case .quiet: .teal
        case .balanced: .blue
        case .performance: .orange
        case .custom: .secondary
        }
    }

    private func previewRow(
        _ title: String,
        rpm: Double,
        maximum: Double,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(rpm.rounded()).formatted()) U/min")
                    .monospacedDigit()
                    .fontWeight(.medium)
            }

            ProgressView(
                value: min(max(rpm / max(maximum, 1), 0), 1)
            )
            .tint(tint)
        }
    }
}


// MARK: - Component details

private struct ComponentDetailsView: View {
    @Environment(AppModel.self) private var model

    private let categories: [SensorCategory] = [
        .cpu, .gpu, .memory, .storage, .power
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(model.preferences.language.text("Komponentenübersicht"))
                .font(.headline)

            if let fan = model.snapshot.fans.first,
               fan.hasKnownLimits,
               let demands = ComponentCurves.details(
                   settings: model.preferences.cooling,
                   snapshot: model.snapshot
               ),
               let highest = demands.max(by: {
                   $0.speed < $1.speed
               }) {

                ForEach(categories, id: \.self) { category in
                    if let demand = demands.first(where: {
                        $0.category == category
                    }) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(categoryName(category))
                                    .fontWeight(.medium)
                                Spacer()
                                Text(
                                    model.preferences.unit.format(
                                        demand.temperature
                                    )
                                )
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                if let threshold = interventionThreshold(category) {
                                    Text(model.preferences.language.uiFormat("fan.threshold", model.preferences.unit.format(threshold)))
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(demand.temperature >= threshold ? Color.orange : Color.secondary)
                                }
                            }

                            HStack {
                                ProgressView(value: demand.speed)
                                    .tint(
                                        demand.category == highest.category
                                        ? Color.orange
                                        : Color.accentColor
                                    )

                                Text(
                                    "\(Int(fan.rpm(forSpeed: demand.speed).rounded()).formatted()) U/min"
                                )
                                .monospacedDigit()
                            }
                        }
                    }
                }

                Divider()

                HStack {
                    VStack(alignment: .leading) {
                        Text(model.preferences.language.text("fan.curveRPM"))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(
                            "\(Int(fan.rpm(forSpeed: highest.speed).rounded()).formatted()) U/min"
                        )
                        .font(.title2.weight(.semibold))
                    }

                    Spacer()

                    VStack(alignment: .trailing) {
                        Text(model.preferences.language.text("Maßgebliche Komponente"))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(categoryName(highest.category))
                            .font(.headline)
                    }
                }

            } else {
                Text(model.preferences.language.text("fan.noComplete"))
                    .foregroundStyle(.secondary)
            }

            Label(
                model.preferences.language.text("fan.thresholdDetail"),
                systemImage: "info.circle"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // Display-only copy of the current AdaptiveCooling entry thresholds.
    private func interventionThreshold(_ category: SensorCategory) -> Double? {
        let base: Double
        switch category {
        case .cpu: base = 78
        case .gpu: base = 70
        case .memory: base = 72
        case .storage: base = 55
        case .power: base = 70
        default: return nil
        }
        switch model.preferences.cooling.preset {
        case .quiet: return base
        case .balanced: return base - 3
        case .performance: return base - 6
        case .custom: return nil
        }
    }

    private func categoryName(
        _ category: SensorCategory
    ) -> String {
        switch category {
        case .cpu: "Prozessor (CPU)"
        case .gpu: "Grafikkarte (GPU)"
        case .memory: "Arbeitsspeicher (RAM)"
        case .storage: "SSD"
        case .power: "Mainboard (PCH)"
        default: "Weitere Komponenten"
        }
    }
}

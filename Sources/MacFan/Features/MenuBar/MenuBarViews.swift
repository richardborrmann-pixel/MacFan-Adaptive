import AppKit
import MacFanCore
import SwiftUI

/// What sits in the menu bar. Tabular digits keep its width steady as values change.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: model.menuBarContent.symbol)
            if let text = model.menuBarContent.text {
                Text(text).monospacedDigit()
            }
        }
        // Settings take effect now rather than on the next refresh.
        .onChange(of: preferences.menuBarDisplay) { model.updateMenuBarContent() }
        .onChange(of: preferences.unit) { model.updateMenuBarContent() }
        .onChange(of: preferences.menuBarSensorID) { model.updateMenuBarContent() }
        // Always on screen, so AppKit code (reopen, notification clicks) can open the window through it.
        .onAppear {
            let openWindow = openWindow
            model.windows.openMainWindowAction = { openWindow(id: WindowID.main) }
        }
    }
}

/// The quick glance: status, the parts that matter, fans, and the one control people reach for.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            header

            VStack(spacing: Theme.Spacing.s) {
                ForEach(model.summaries.filter { $0.category.isSafetyRelevant }) { summary in
                    HStack {
                        Label(summary.category.localizedTitle(model.preferences.language), systemImage: summary.category.symbol)
                        Spacer()
                        TemperatureText(celsius: summary.hottest.celsius, font: .body.weight(.medium))
                            .foregroundStyle(summary.level >= .hot ? summary.level.tint : .primary)
                    }
                }
                if let watts = model.snapshot.systemPower {
                    HStack {
                        Label(model.preferences.language.text("Leistungsaufnahme"), systemImage: "bolt")
                        Spacer()
                        Text(Watts.format(watts)).font(.body.weight(.medium)).monospacedDigit()
                    }
                }
            }

            if !model.topApps.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(model.preferences.language.text("CPU-Auslastung")).font(.caption).foregroundStyle(.secondary)
                    ForEach(model.topApps.prefix(3)) { app in
                        AppActivityRow(app: app)
                    }
                }
            }

            if !model.snapshot.fans.isEmpty {
                Divider()
                fans
            }

            Divider()
            footer
        }
        .padding(Theme.Spacing.l)
        .frame(width: 300)
        .whileVisible {
            guard !Task.isCancelled else { return }
            model.windows.recordDiagnostic("Menu bar panel visible")
            defer { model.windows.recordDiagnostic("Menu bar panel visibility task ended") }
            await model.keepDisplayCurrent()
        }
        .whileVisible { await model.watchActivity() }
    }

    private var header: some View {
        let status = model.status
        return HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Image(systemName: status.level.symbol)
                .font(.title2)
                .foregroundStyle(status.level.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(status.headline).font(.headline)
                Text(status.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var fans: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ForEach(model.snapshot.fans) { fan in
                HStack {
                    Text(model.preferences.language.uiFormat("ui.fan", model.preferences.language.number(fan.index + 1)))
                    Spacer()
                    RPMText(rpm: fan.currentRPM).foregroundStyle(.secondary)
                }
            }

            Picker(model.preferences.language.text("Lüfterregelung"), selection: Binding(
                get: { model.preferences.cooling.mode },
                set: { model.setCoolingMode($0) }
            )) {
                ForEach(CoolingMode.allCases, id: \.self) { mode in
                    Text(mode.localizedMenuTitle(model.preferences.language)).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(!model.allowsFanControl)
            if !model.allowsFanControl {
                Text(model.preferences.language.text("monitoringOnly"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if model.preferences.cooling.mode.requiresHelper && !model.helper.isReady {
                Button {
                    openMainWindow()
                } label: {
                    Label(model.preferences.language.text("menu.setup"), systemImage: "lock.shield")
                        .font(.caption)
                }
                .buttonStyle(.link)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button(model.preferences.language.text("MacFan öffnen"), action: openMainWindow)
            Spacer()
            SettingsLink {
                Image(systemName: "gearshape")
            }
            .help(model.preferences.language.text("Einstellungen"))
            .accessibilityLabel(model.preferences.language.text("Einstellungen"))
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .help(model.preferences.language.text("menu.quitHint"))
            .accessibilityLabel(model.preferences.language.text("MacFan beenden"))
            .accessibilityHint(model.preferences.language.text("fan.safetyFootnote"))
        }
        .buttonStyle(.borderless)
    }

    private func openMainWindow() {
        model.windows.openMainWindowAction = { openWindow(id: WindowID.main) }
        model.windows.openMainWindow()
    }
}

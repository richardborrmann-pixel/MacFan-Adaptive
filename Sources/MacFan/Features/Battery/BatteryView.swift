import MacFanCore
import SwiftUI

struct BatteryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            if let battery = model.snapshot.battery {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    HealthHero(battery: battery)
                    BatteryFacts(battery: battery, temperature: temperature(of: battery), systemPower: model.snapshot.systemPower)
                }
                .padding(Theme.Spacing.xl)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(model.preferences.language.text("hardware.batteryUnavailable"), systemImage: "battery.0percent",
                                       description: Text(model.preferences.language.text("hardware.batteryUnavailableDetail")))
                    .padding(.top, Theme.Spacing.xxl)
            }
        }
        .navigationTitle(model.preferences.language.text("Akku"))
    }

    /// Recent macOS no longer publishes battery temperature in IORegistry; the SMC sensor has it.
    private func temperature(of battery: BatteryInfo) -> Double? {
        battery.celsius ?? model.snapshot.hottest(in: [.battery])?.celsius
    }
}

private struct HealthHero: View {
    @Environment(Preferences.self) private var preferences
    let battery: BatteryInfo
    private var displayHealth: Double { min(max(battery.health, 0), 1) }

    var body: some View {
        HStack(spacing: Theme.Spacing.xl) {
            ZStack {
                FanGauge(load: displayHealth, tint: tint, lineWidth: 10)
                VStack(spacing: 0) {
                    Text(preferences.language.percent(displayHealth))
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(preferences.language.text("ui.capacity")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 120, height: 120)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(headline).font(.largeTitle.weight(.bold))
                Text(detail)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        battery.condition == .normal ? .green : .orange
    }

    private var headline: String {
        preferences.language.text(battery.condition == .normal ? "ui.healthGood" : "ui.service")
    }

    private var detail: String {
        if battery.condition == .normal {
            return preferences.language.uiFormat("ui.healthDetail", preferences.language.percent(displayHealth))
        }
        return preferences.language.text("ui.serviceDetail")
    }
}

private struct BatteryFacts: View {
    @Environment(Preferences.self) private var preferences
    let battery: BatteryInfo
    let temperature: Double?
    let systemPower: Double?

    /// Small currents are measurement noise around "full and idle".
    private var batteryFlow: (title: String, value: String)? {
        guard let watts = battery.power, abs(watts) >= 0.5 else { return nil }
        return watts > 0 ? ("Ladeleistung", Watts.format(watts)) : ("Entladeleistung", Watts.format(-watts))
    }

    var body: some View {
        Card {
            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.xl, verticalSpacing: Theme.Spacing.m) {
                row("Ladestand") {
                    HStack(spacing: Theme.Spacing.s) {
                        ProgressView(value: battery.charge)
                            .frame(width: 120)
                        Text(preferences.language.percent(battery.charge)).monospacedDigit()
                    }
                }
                Divider()
                row("Stromquelle") {
                    if battery.isPluggedIn, let watts = battery.adapterWatts {
                        Text(preferences.language.uiFormat(battery.isCharging ? "ui.adapterCharging" : "ui.adapter", preferences.language.number(watts)))
                    } else {
                        Text(preferences.language.text(battery.isPluggedIn ? (battery.isCharging ? "Netzteil · lädt" : "Netzteil") : "Akku"))
                    }
                }
                if let flow = batteryFlow {
                    Divider()
                    row(flow.title) {
                        Text(flow.value).monospacedDigit()
                    }
                }
                if let minutes = battery.minutesRemaining {
                    Divider()
                    row(battery.isCharging ? "Bis vollständig geladen" : "Restlaufzeit") {
                        Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                    }
                }
                if let systemPower {
                    Divider()
                    row("Leistungsaufnahme") {
                        Text(Watts.format(systemPower)).monospacedDigit()
                    }
                }
                Divider()
                row("Ladezyklen") {
                    Text(preferences.language.uiFormat("ui.cycles", preferences.language.number(battery.cycleCount), preferences.language.number(battery.ratedCycles)))
                        .monospacedDigit()
                }
                Divider()
                row("Volle Ladekapazität") {
                    Text(preferences.language.uiFormat("ui.mah", preferences.language.number(battery.fullChargeCapacity)))
                        .monospacedDigit()
                }
                Divider()
                row("Designkapazität") {
                    Text(preferences.language.uiFormat("ui.mah", preferences.language.number(battery.designCapacity)))
                        .monospacedDigit()
                }
                if let temperature {
                    Divider()
                    row("Temperatur") {
                        let level = SensorCategory.battery.thresholds.level(for: temperature)
                        HStack(spacing: Theme.Spacing.s) {
                            TemperatureText(celsius: temperature, fractionDigits: 1, showsUnit: true)
                            if level > .cool { LevelBadge(level: level) }
                        }
                    }
                }
            }
        }
    }

    private func row<Content: View>(_ title: String, @ViewBuilder value: () -> Content) -> some View {
        GridRow {
            Text(preferences.language.text(title)).foregroundStyle(.secondary)
            value()
        }
    }
}

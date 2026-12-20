import MacFanCore
import SwiftUI

struct BatteryView: View {
    @Environment(AppModel.self) private var model
    @LegacyState private var chargeLimit: BatteryChargeLimit = .unavailable

    var body: some View {
        ScrollView {
            if let battery = model.snapshot.battery {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    HealthHero(battery: battery)
                    if BatteryChargeLimitService.supportedPlatform {
                        BatteryChargeLimitCard(reading: $chargeLimit)
                    }
                    BatteryLearningCard(battery: battery)
                    BatteryFacts(battery: battery, temperature: temperature(of: battery), systemPower: model.snapshot.systemPower, chargeLimit: chargeLimit)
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
    let chargeLimit: BatteryChargeLimit

    private var chargingStatus: String {
        guard let charging = battery.chargingReported else { return "battery.unknown" }
        if charging { return "battery.charging" }
        if let power = battery.power, power < -0.5 { return "battery.discharging" }
        return "battery.notCharging"
    }

    private var statusColor: Color {
        switch chargingStatus {
        case "battery.charging": return .green
        case "battery.discharging": return .orange
        default: return .secondary
        }
    }

    private func measurement(_ value: Double?, digits: Int, unit: String) -> String {
        guard let value, value.isFinite else { return preferences.language.text("battery.unknown") }
        return value.formatted(.number.precision(.fractionLength(digits)).locale(preferences.language.locale)) + " " + unit
    }

    var body: some View {
        Card {
            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.xl, verticalSpacing: Theme.Spacing.m) {
                row("Ladestand") {
                    HStack(spacing: Theme.Spacing.s) {
                        BatteryChargeBar(charge: battery.charge, limit: chargeLimit.percent)
                            .frame(width: 150)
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
                Divider()
                row("battery.status") { Text(preferences.language.text(chargingStatus)).foregroundStyle(statusColor) }
                Divider()
                row("battery.power") { Text(measurement(battery.power, digits: 2, unit: "W")).monospacedDigit() }
                Divider()
                row("battery.voltage") { Text(measurement(battery.voltage, digits: 3, unit: "V")).monospacedDigit() }
                Divider()
                row("battery.current") { Text(measurement(battery.amperage.map { $0 * 1000 }, digits: 0, unit: "mA")).monospacedDigit() }
                if let minutes = battery.minutesRemaining {
                    Divider()
                    row(battery.isCharging ? "Bis vollständig geladen" : "Restlaufzeit") {
                        Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                    }
                }
                if let systemPower {
                    Divider()
                    row("battery.systemPower") {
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
                Divider()
                row("battery.rawHealth") {
                    Text(battery.health.formatted(.percent.precision(.fractionLength(2)).locale(preferences.language.locale))).monospacedDigit()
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

/// The marker reflects only the confirmed native setting, never the pending picker value.
private struct BatteryChargeBar: View {
    @Environment(Preferences.self) private var preferences
    let charge: Double
    let limit: Int?

    private var fraction: Double { charge.isFinite ? min(max(charge, 0), 1) : 0 }
    private var limitFraction: Double? { limit.flatMap { (80...100).contains($0) ? Double($0) / 100 : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let boundary = limitFraction ?? 1
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Rectangle().fill(Color.accentColor)
                        .frame(width: width * CGFloat(min(fraction, boundary)))
                    if fraction > boundary {
                        Rectangle().fill(Color.orange)
                            .frame(width: width * CGFloat(fraction - boundary))
                            .offset(x: width * CGFloat(boundary))
                    }
                }
                .clipShape(Capsule())
                .overlay(alignment: .leading) {
                    if let limitFraction {
                        Rectangle().fill(Color.primary)
                            .frame(width: 2, height: 13)
                            .offset(x: max(0, min(width - 2, width * CGFloat(limitFraction) - 1)))
                    }
                }
            }
            .frame(height: 10)
            if let limit, limitFraction != nil {
                Text(preferences.language.text("battery.limit") + ": " + preferences.language.percent(Double(limit) / 100))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(preferences.language.text("Ladestand")))
        .accessibilityValue(Text(preferences.language.percent(fraction) + (limitFraction.map { ", " + preferences.language.text("battery.limit") + ": " + preferences.language.percent($0) } ?? "")))
    }
}

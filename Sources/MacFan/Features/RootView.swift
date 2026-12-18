import AppKit
import MacFanCore
import SwiftUI

/// Sidebar items are named for what they contain, so it's obvious where everything lives.
enum Destination: String, CaseIterable, Identifiable, Hashable {
    case overview
    case sensors
    case fans
    case battery

    var id: Self { self }

    static func available(for snapshot: HardwareSnapshot, hasStarted: Bool) -> [Self] {
        allCases.filter { item in
            switch item {
            case .fans: !snapshot.isConfirmedFanless
            case .battery: !hasStarted || snapshot.batteryPresence != .absent
            default: true
            }
        }
    }

    var localizationKey: String {
        switch self {
        case .overview: "Übersicht"
        case .sensors: "Sensoren"
        case .fans: "Lüfter"
        case .battery: "Akku"
        }
    }

    var title: LocalizedStringKey { LocalizedStringKey(localizationKey) }

    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.67percent"
        case .sensors: "thermometer.medium"
        case .fans: "fan"
        case .battery: "battery.75percent"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    // Single-window app: reopen where the user left off.
    @AppStorage("destination") private var destination: Destination = .overview
    @LegacyState private var detail: DetailTarget?

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Section {
                    ForEach(availableDestinations) { item in
                        Label(preferences.language.text(item.localizationKey), systemImage: item.symbol)
                            .badge(badge(for: item))
                            .tag(item)
                    }
                }

                Section(preferences.language.text("Angeheftet")) {
                    ForEach(pinnedReadings) { reading in
                        PinnedSensorRow(reading: reading)
                    }
                    if pinnedReadings.isEmpty {
                        Text(preferences.language.text("Sensor per Rechtsklick hier anheften."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .selectionDisabled()
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    SidebarStatus { destination = .overview }
                    MadidiProjectLink()
                }
            }
            .navigationSplitViewColumnWidth(min: 280, ideal: 300, max: 420)
        } detail: {
            switch availableDestinations.contains(destination) ? destination : .overview {
            case .overview: OverviewView(destination: $destination)
            case .sensors: SensorsView()
            case .fans: FansView()
            case .battery: BatteryView()
            }
        }
        .onChange(of: availableDestinations) { _, available in
            if !available.contains(destination) { destination = .overview }
        }
        .whileVisible { await model.keepDisplayCurrent() }
        .environment(\.showDetail, ShowDetailAction { detail = $0 })
        .sheet(item: $detail) { target in
            HistoryDetailView(target: target)
        }
    }

    private var availableDestinations: [Destination] {
        Destination.available(for: model.snapshot, hasStarted: model.hasStarted)
    }

    private var pinnedReadings: [SensorReading] {
        preferences.pinnedSensorIDs.compactMap(model.snapshot.reading(id:))
    }

    /// The one number each section is about, so the sidebar answers questions on its own.
    private func badge(for item: Destination) -> Text? {
        switch item {
        case .overview:
            return nil
        case .sensors:
            return model.snapshot.hottest().map { Text(preferences.unit.format($0.celsius)) }
        case .fans:
            return model.fastestFanRPM.map { Text(preferences.language.uiFormat("ui.rpm", preferences.language.number(Int($0.rounded())))) }
        case .battery:
            return model.snapshot.battery.map { Text(preferences.language.percent($0.charge)) }
        }
    }

    /// `List` selection is optional; the destination never is.
    private var selection: Binding<Destination?> {
        Binding { availableDestinations.contains(destination) ? destination : .overview } set: { if let new = $0, availableDestinations.contains(new) { destination = new } }
    }
}

private struct PinnedSensorRow: View {
    @Environment(Preferences.self) private var preferences
    @Environment(\.showDetail) private var showDetail
    let reading: SensorReading

    var body: some View {
        Button {
            showDetail(.sensor(id: reading.id))
        } label: {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: reading.sensor.category.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(preferences.language.sensorName(reading.sensor.name)).lineLimit(1)
                Spacer(minLength: Theme.Spacing.xs)
                TemperatureText(celsius: reading.celsius)
                    .foregroundStyle(reading.level >= .hot ? reading.level.tint : .secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(preferences.language.text("Lösen")) { preferences.togglePin(reading.id) }
        }
        .help(preferences.language.text("Verlauf anzeigen"))
    }
}

/// A local project logo; the browser opens only after explicit user interaction.
private struct MadidiProjectLink: View {
    @Environment(Preferences.self) private var preferences
    private static let website = URL(string: "https://madidi-kullpana-ecolodge.info/")!
    private static let logo: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MadidiProjectLogo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        Link(destination: Self.website) {
            HStack(alignment: .center, spacing: Theme.Spacing.s) {
                if let logo = Self.logo {
                    Image(nsImage: logo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: "MADIDI KULLPANA ECOLODGE")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(preferences.language.text("project.madidi.support"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(preferences.language.text("project.madidi.website"))
        .accessibilityLabel(Text(verbatim: "MADIDI KULLPANA ECOLODGE"))
        .accessibilityHint(Text(preferences.language.text("project.madidi.website")))
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.m)
    }
}

/// How the Mac is doing and who runs the fans, visible from every page.
private struct SidebarStatus: View {
    @Environment(AppModel.self) private var model
    let onOpen: () -> Void

    var body: some View {
        let status = model.status
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: Theme.Spacing.s) {
                Image(systemName: status.level.symbol)
                    .foregroundStyle(status.level.tint)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(status.headline)
                        .font(.callout.weight(.semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.m)
            .background(status.level.tint.opacity(0.1), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressableButtonStyle())
        .padding(Theme.Spacing.m)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = []
        if !model.snapshot.fans.isEmpty {
            parts.append(CoolingModeTag.localizedText(for: model.cooling.state, mode: model.preferences.cooling.mode, language: model.preferences.language))
        }
        if let watts = model.snapshot.systemPower {
            parts.append(Watts.format(watts))
        }
        return parts.joined(separator: " · ")
    }
}

/// ⌘1…⌘4 jump between sections, as in Finder and Mail.
struct NavigationCommands: Commands {
    @AppStorage("destination") private var destination: Destination = .overview

    var body: some Commands {
        CommandGroup(before: .sidebar) {
            ForEach(Array(Destination.allCases.enumerated()), id: \.element) { index, item in
                Button(AppModel.shared.preferences.language.text(item.localizationKey)) { destination = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(!Destination.available(for: AppModel.shared.snapshot, hasStarted: AppModel.shared.hasStarted).contains(item))
            }
            Divider()
        }
    }
}

import AppKit
import MacFanCore
import SwiftUI

struct SensorsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var preferences
    @LegacyState private var searchText = ""

    var body: some View {
        @Bindable var preferences = preferences

        List {
            ForEach(groups, id: \.category) { group in
                Section {
                    ForEach(group.readings) { reading in
                        SensorRow(reading: reading, history: model.history.values(for: reading.id))
                    }
                } header: {
                    Label(group.category.localizedTitle(preferences.language), systemImage: group.category.symbol)
                }
            }
        }
        .overlay {
            if groups.isEmpty {
                if searchText.isEmpty {
                    ContentUnavailableView(preferences.language.text("Keine Sensoren"), systemImage: "thermometer.medium.slash",
                                           description: Text(preferences.language.text("MacFan konnte keine Temperatursensoren finden.")))
                } else {
                    ContentUnavailableView.search(text: searchText)
                }
            }
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: Text(preferences.language.text("Sensoren filtern")))
        .toolbar {
            Toggle(isOn: $preferences.showsUnidentifiedSensors) {
                Label(preferences.language.text("Unbekannte Sensoren anzeigen"), systemImage: "line.3.horizontal.decrease.circle")
            }
            .help(preferences.language.text("Gefundene Sensoren ohne bekannte Bezeichnung anzeigen"))
        }
        .navigationTitle(preferences.language.text("Sensoren"))
        .navigationSubtitle(Text(preferences.language.uiFormat("ui.sensorCounts", preferences.language.number(model.snapshot.readings.filter { $0.sensor.isIdentified }.count), preferences.language.number(model.snapshot.readings.filter { !$0.sensor.isIdentified }.count))))
    }

    private var groups: [(category: SensorCategory, readings: [SensorReading])] {
        let filtered = model.visibleReadings.filter { reading in
            searchText.isEmpty
                || reading.sensor.name.localizedCaseInsensitiveContains(searchText)
                || preferences.language.sensorName(reading.sensor.name).localizedCaseInsensitiveContains(searchText)
                || reading.sensor.rawKey.localizedCaseInsensitiveContains(searchText)
        }
        return Dictionary(grouping: filtered, by: \.sensor.category)
            .sorted { $0.key < $1.key }
            .map { ($0.key, $0.value) }
    }
}

private struct SensorRow: View {
    @Environment(Preferences.self) private var preferences
    @Environment(\.showDetail) private var showDetail
    let reading: SensorReading
    let history: [Double]

    var body: some View {
        // A button, not a tap gesture, so the row can be reached with Tab and opened with Space.
        Button { showDetail(.sensor(id: reading.id)) } label: { row }
            .buttonStyle(.plain)
            .help(preferences.language.text("sensor.historyHelp"))
            .contextMenu { menu }
            .accessibilityLabel(Text(preferences.language.sensorName(reading.sensor.name)))
            .accessibilityValue(accessibilityValue)
            .accessibilityHint(Text(preferences.language.text("sensor.historyHint")))
    }

    private var row: some View {
        HStack(spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(preferences.language.sensorName(reading.sensor.name))
                    if preferences.isPinned(reading.id) {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .help(preferences.language.text("sensor.pinned"))
                    }
                    if isInMenuBar {
                        Image(systemName: "menubar.rectangle")
                            .foregroundStyle(.secondary)
                            .help(preferences.language.text("sensor.menuShown"))
                    }
                }
                Text(reading.sensor.rawKey + (reading.sensor.isIdentified ? "" : " · " + preferences.language.text("thermal.unverifiedShort")))
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            Sparkline(values: history, tint: reading.sensor.isIdentified ? reading.level.tint : .secondary)
                .frame(width: 96, height: 22)

            if reading.sensor.isIdentified && reading.level >= .hot {
                // Not colour alone: a symbol marks a hot reading too.
                Image(systemName: reading.level.symbol)
                    .foregroundStyle(reading.level.tint)
                    .accessibilityHidden(true)
            }
            TemperatureText(celsius: reading.celsius, font: .body.weight(.medium), fractionDigits: 1)
                .foregroundStyle(reading.sensor.isIdentified && reading.level >= .hot ? reading.level.tint : .primary)
                .frame(minWidth: 56, alignment: .trailing)
        }
        .padding(.vertical, Theme.Spacing.xxs)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var menu: some View {
        Button(preferences.language.text("Verlauf anzeigen")) { showDetail(.sensor(id: reading.id)) }
        Button(preferences.isPinned(reading.id) ? preferences.language.text("sensor.unpin") : preferences.language.text("sensor.pin")) {
            preferences.togglePin(reading.id)
        }
        Divider()
        Button(isInMenuBar ? preferences.language.text("sensor.menuReset") : preferences.language.text("sensor.menuShow")) {
            preferences.menuBarSensorID = isInMenuBar ? nil : reading.id
        }
        Button(preferences.language.text("sensor.curve")) {
            preferences.cooling.source = .sensor(id: reading.id)
        }
        Divider()
        Button(preferences.language.text("sensor.copy")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(reading.sensor.rawKey, forType: .string)
        }
    }

    /// What the row shows, including the pin and menu bar marks that are only icons on screen.
    private var accessibilityValue: Text {
        var value = Text("\(preferences.unit.format(reading.celsius, fractionDigits: 1)), ") + (reading.sensor.isIdentified ? Text(reading.level.localizedLabel(preferences.language)) : Text(preferences.language.text("thermal.unverifiedShort")))
        if preferences.isPinned(reading.id) { value = value + Text(", ") + Text(preferences.language.text("sensor.pinned")) }
        if isInMenuBar { value = value + Text(", ") + Text(preferences.language.text("sensor.menuShown")) }
        return value
    }

    private var isInMenuBar: Bool { preferences.menuBarSensorID == reading.id }
}

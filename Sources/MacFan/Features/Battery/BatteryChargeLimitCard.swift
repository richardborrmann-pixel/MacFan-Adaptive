import AppKit
import MacFanCore
import SwiftUI

struct BatteryChargeLimitCard: View {
    @Environment(Preferences.self) private var preferences
    @LegacyState private var service = BatteryChargeLimitService()
    @Binding var reading: BatteryChargeLimit
    @LegacyState private var selected: Int? = nil
    @LegacyState private var shortcutAvailable = false
    @LegacyState private var refreshing = false
    @LegacyState private var applying = false
    @LegacyState private var message: String? = nil
    @LegacyState private var showingSetup = false

    private var language: AppLanguage { preferences.language }

    private var reportedLimit: String {
        switch reading {
        case .value(let value): language.percent(Double(value) / 100)
        case .notReported: language.text("battery.limitNotReported")
        case .conflicting: language.text("battery.limitConflicting")
        case .unavailable: language.text("battery.unknown")
        }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text(language.text("battery.management")).font(.headline)
                if shortcutAvailable && reading.canRequestChange {
                    Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.xl, verticalSpacing: Theme.Spacing.s) {
                        GridRow {
                            Text(language.text("battery.desiredLimit"))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(language.text("battery.activeLimit"))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        GridRow(alignment: .firstTextBaseline) {
                            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                                Picker(language.text("battery.desiredLimit"), selection: $selected) {
                                    Text(language.text("battery.chooseLimit")).tag(Optional<Int>.none)
                                    ForEach(BatteryChargeLimit.choices, id: \.self) { value in
                                        Text(language.percent(Double(value) / 100)).monospacedDigit().tag(Optional(value))
                                    }
                                }
                                .labelsHidden()
                                .font(.body)
                                .frame(maxWidth: 140)
                                Button(language.text("battery.apply")) {
                                    guard let value = selected, !applying, !refreshing else { return }
                                    applying = true
                                    message = nil
                                    Task {
                                        let result = await service.apply(value)
                                        reading = result.reading
                                        message = result.confirmed ? "battery.applied" : "battery.notConfirmed"
                                        applying = false
                                    }
                                }
                                .disabled(selected == nil || selected == reading.percent || applying || refreshing)
                            }
                            activeLimitControl
                        }
                    }
                    if applying { ProgressView().controlSize(.small) }
                } else {
                    HStack {
                        Text(language.text("battery.activeLimit")).foregroundStyle(.secondary)
                        Spacer()
                        activeLimitControl
                    }
                }
                if !shortcutAvailable {
                    Text(language.text("battery.shortcutMissing")).font(.caption).foregroundStyle(.secondary)
                    Button(language.text("battery.setup")) { showingSetup = true }
                        .disabled(refreshing || applying)
                }
                if let message {
                    Text(language.text(message)).font(.caption).foregroundStyle(.secondary)
                }
                Label(language.text("battery.appleManaged"), systemImage: "checkmark.shield")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showingSetup, onDismiss: {
            Task { await refresh(checkShortcut: true) }
        }) {
            BatteryShortcutSetupSheet(language: language)
        }
        .task {
            await refresh(checkShortcut: true)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { break }
                if !Task.isCancelled { await refresh(checkShortcut: false) }
            }
        }
    }

    private var activeLimitControl: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Text(reportedLimit).font(.body).monospacedDigit()
            Button {
                Task { await refresh(checkShortcut: true) }
            } label: { Image(systemName: "arrow.clockwise") }
            .help(language.text("battery.refreshLimit"))
            .accessibilityLabel(Text(language.text("battery.refreshLimit")))
            .disabled(refreshing || applying)
        }
        .accessibilityElement(children: .contain)
    }

    private func refresh(checkShortcut: Bool) async {
        guard !refreshing, !applying else { return }
        refreshing = true
        defer { refreshing = false }
        let previous = reading.percent
        let current = await service.read()
        if checkShortcut { shortcutAvailable = await service.hasShortcut() }
        guard !Task.isCancelled else { return }
        reading = current
        if selected == nil || selected == previous {
            selected = current.percent.flatMap { BatteryChargeLimit.choices.contains($0) ? $0 : nil }
        }
    }
}

/// Guided, user-approved setup. Never imports or runs an unreviewed shortcut.
private struct BatteryShortcutSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    let language: AppLanguage
    @LegacyState private var openFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Label(language.text("battery.setup"), systemImage: "battery.75percent")
                .font(.title2.weight(.semibold))
            Text(language.text("battery.setupIntro"))
                .foregroundStyle(.secondary)
            ForEach(1...4, id: \.self) { step in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(step).").monospacedDigit().foregroundStyle(.secondary)
                    Text(language.text("battery.setupStep\(step)"))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(BatteryChargeLimitService.shortcutName)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
            Label(language.text("battery.setupTrust"), systemImage: "checkmark.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if openFailed {
                Text(language.text("battery.setupOpenFailed"))
                    .foregroundStyle(.orange).font(.caption)
            }
            HStack {
                Button(language.text("battery.setupOpen")) {
                    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") else {
                        openFailed = true
                        return
                    }
                    openFailed = !NSWorkspace.shared.open(url)
                }
                Spacer()
                Button(language.text("battery.setupCheck")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

import MacFanCore
import SwiftUI

struct BatteryLearningCard: View {
    @Environment(AppModel.self) private var model
    let battery: BatteryInfo

    var body: some View {
        let language = model.preferences.language
        let log = model.batteryLearning
        let usable = battery.learningCapacity.map { log.matches($0) } ?? false
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: LocalizedStringKey(language.text("batteryLearning.title")))
                HStack {
                    Text(language.text(log.referenceCapacity == nil ? "batteryLearning.learning" : "batteryLearning.referenceReady"))
                        .font(.headline)
                    Spacer()
                    Text(language.percent(Double(log.progress) / 100)).font(.title2.weight(.semibold)).monospacedDigit()
                }
                SelvaLearningView(progress: log.progress, animationsEnabled: model.preferences.selvaAnimationsEnabled,
                                  language: language, artwork: model.preferences.batterySelvaArtwork)
                HStack {
                    Text(language.text("batteryLearning.motif"))
                    Spacer()
                    Picker(language.text("batteryLearning.motif"), selection: Binding(
                        get: { model.preferences.batterySelvaArtwork },
                        set: { model.preferences.batterySelvaArtwork = $0 })) {
                        ForEach(SelvaArtwork.batteryChoices, id: \.self) { artwork in
                            Text(language.text(artwork.labelKey)).tag(artwork)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
                Divider()
                row("batteryLearning.days", "\(language.number(log.qualifiedDays)) / \(language.number(BatteryLearningLog.requiredDays))")
                if log.referenceCapacity == nil {
                    row("batteryLearning.hours", "\(language.number(log.lastDayHours)) / 3")
                }
                if model.batteryLearningStorageProblem {
                    Label(language.text("batteryLearning.storage"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                if !usable {
                    Label(language.text(battery.learningCapacity == nil ? "batteryLearning.unavailable" : "batteryLearning.mismatch"),
                          systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                } else {
                    if let reference = log.referenceCapacity {
                        row("batteryLearning.reference", capacity(reference))
                        row("batteryLearning.comparisonDays", "\(language.number(log.recentComparisonDays)) / \(language.number(BatteryLearningLog.comparisonDays))")
                    }
                    if let recent = log.recentCapacity, let change = log.capacityChange {
                        row("batteryLearning.recent", capacity(recent))
                        row("batteryLearning.change", change.formatted(.percent.precision(.fractionLength(1))
                            .sign(strategy: .always(includingZero: false)).locale(language.locale)))
                    }
                }
                Text(language.text("batteryLearning.explanation"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func capacity(_ value: Double) -> String {
        let language = model.preferences.language
        return language.uiFormat("ui.mah", language.number(Int(value.rounded())))
    }

    private func row(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(model.preferences.language.text(key)).foregroundStyle(.secondary)
            Spacer(minLength: Theme.Spacing.s)
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }
}

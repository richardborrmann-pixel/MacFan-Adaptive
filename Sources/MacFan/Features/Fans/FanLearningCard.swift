import MacFanCore
import SwiftUI

/// Data readiness, not a diagnostic confidence or wear score.
struct FanLearningCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let language = model.preferences.language
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: LocalizedStringKey(language.text("fanLearning.title")))
                if let progress = model.coolingLearningProgress {
                    HStack(alignment: .firstTextBaseline) {
                        Text(language.text(progress.comparison == nil ? "fanLearning.learning" : "fanLearning.ready"))
                            .font(.headline)
                        Spacer(minLength: Theme.Spacing.m)
                        Text(language.percent(Double(progress.percent) / 100))
                            .font(.title2.weight(.semibold)).monospacedDigit()
                    }
                    SelvaLearningView(progress: progress.percent,
                                      animationsEnabled: model.preferences.selvaAnimationsEnabled,
                                      language: language)
                    Divider()
                    criterion("fanLearning.usualDays", progress.usualDays, CoolingLog.minimumUsualDays)
                    criterion("fanLearning.recentDays", progress.recentDays, CoolingLog.minimumRecentDays)
                    criterion("fanLearning.overlap", progress.overlapMinutes, CoolingLog.minimumOverlapMinutes)
                    if let comparison = progress.comparison {
                        Divider()
                        let detailKey = switch comparison.verdict {
                        case .usual: "insight.usualDetail"
                        case .warmer: "insight.warmerDetail"
                        case .fansWorkingHarder: "insight.fansDetail"
                        }
                        Text(language.text(detailKey))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(language.text("fanLearning.explanation"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(language.text("fanLearning.paused"))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func criterion(_ key: String, _ count: Int, _ required: Int) -> some View {
        let language = model.preferences.language
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(language.text(key)).font(.callout)
                Spacer(minLength: Theme.Spacing.s)
                Text("\(language.number(min(max(0, count), required))) / \(language.number(required))")
                    .font(.callout.monospacedDigit())
            }
            ProgressView(value: Double(min(max(0, count), required)), total: Double(required))
                .accessibilityLabel(Text(language.text(key)))
        }
    }
}

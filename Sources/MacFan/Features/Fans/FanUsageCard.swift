import MacFanCore
import SwiftUI

struct FanUsageCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let language = model.preferences.language
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                SectionTitle(title: LocalizedStringKey(language.text("fanUsage.title")))
                if model.fanUsageStorageProblem {
                    Label(language.text("fanUsage.storageProblem"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.snapshot.fans) { fan in
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text(language.uiFormat("ui.fan", language.number(fan.index + 1)))
                            .font(.headline)
                        if let usage = model.fanUsage.fans[fan.index] {
                            metric("fanUsage.running", duration(usage.runningSeconds))
                            metric("fanUsage.stopped", duration(usage.stoppedSeconds))
                            if let average = usage.averageRunningRPM {
                                metric("fanUsage.average", rpm(average))
                                metric("fanUsage.peak", rpm(usage.peakRPM))
                                distribution(usage)
                                    .frame(height: 8)
                                    .accessibilityHidden(true)
                                metric("fanUsage.low", duration(usage.lowSeconds), color: .blue)
                                metric("fanUsage.medium", duration(usage.mediumSeconds), color: .teal)
                                metric("fanUsage.high", duration(usage.highSeconds), color: .orange)
                                metric("fanUsage.unknown", duration(usage.unclassifiedSeconds), color: .gray)
                            }
                        } else {
                            Text(language.text("fanUsage.waiting"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                }
                Text(language.text("fanUsage.explanation"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func duration(_ seconds: Double) -> String {
        let language = model.preferences.language
        let minutes = Int(seconds / 60)
        if seconds > 0 && minutes == 0 { return language.text("fanUsage.lessThanMinute") }
        return language.uiFormat("fanUsage.duration", language.number(minutes / 60), language.number(minutes % 60))
    }

    private func rpm(_ value: Double) -> String {
        let language = model.preferences.language
        return language.uiFormat("ui.rpm", language.number(Int(value.rounded())))
    }

    private func metric(_ key: String, _ value: String, color: Color? = nil) -> some View {
        HStack {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(model.preferences.language.text(key)).foregroundStyle(.secondary)
            Spacer(minLength: Theme.Spacing.s)
            Text(value).monospacedDigit()
        }
        .font(.callout)
    }

    private func distribution(_ usage: FanUsage) -> some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                Rectangle().fill(Color.blue).frame(width: proxy.size.width * CGFloat(usage.lowSeconds / usage.runningSeconds))
                Rectangle().fill(Color.teal).frame(width: proxy.size.width * CGFloat(usage.mediumSeconds / usage.runningSeconds))
                Rectangle().fill(Color.orange).frame(width: proxy.size.width * CGFloat(usage.highSeconds / usage.runningSeconds))
                Rectangle().fill(Color.gray).frame(width: proxy.size.width * CGFloat(usage.unclassifiedSeconds / usage.runningSeconds))
            }
            .clipShape(Capsule())
        }
    }
}

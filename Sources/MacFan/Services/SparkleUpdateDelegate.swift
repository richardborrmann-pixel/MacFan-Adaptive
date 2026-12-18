import Foundation
import MacFanCore
import Sparkle

/// Keep the feed fixed and fail closed for updates outside our release policy.
@MainActor
final class SparkleUpdateDelegate: NSObject, SPUUpdaterDelegate {
    private let policy: SparkleUpdatePolicy

    init(policy: SparkleUpdatePolicy) {
        self.policy = policy
        super.init()
    }

    func feedURLString(for updater: SPUUpdater) -> String? { policy.feed }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        policy.includesBeta ? ["beta"] : []
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        guard policy.permits(versionString: item.versionString, displayVersion: item.displayVersionString,
                             installationType: item.installationType, hardware: item.hardwareRequirements,
                             url: item.fileURL, channel: item.channel,
                             hasDeltas: item.deltaUpdates?.isEmpty == false || item.isDeltaUpdate,
                             contentLength: item.contentLength) else {
            throw NSError(domain: "MacFanAdaptive.UpdatePolicy", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: AppModel.shared.preferences.language.text("update.policyRejected")])
        }
    }
}

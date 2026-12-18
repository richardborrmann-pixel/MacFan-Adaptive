import AppKit
import Foundation
import MacFanCore
import Observation
import Sparkle

/// ARM64 uses signed Sparkle updates; experimental Intel builds retain the read-only GitHub check.
@Observable
final class UpdateManager {
    private let installed: ReleaseVersion?
    private let sparklePolicy: SparkleUpdatePolicy?
    @ObservationIgnored private var sparkleDelegate: SparkleUpdateDelegate?
    @ObservationIgnored private var sparkleController: SPUStandardUpdaterController?
    @ObservationIgnored private var sparkleObservations: [NSKeyValueObservation] = []
    private var sparkleCanCheck = false
    private var sparkleAutomatic = false
    private var githubAutomatic = false
    private(set) var statusKey = "update.notChecked"
    private(set) var availableVersion: ReleaseVersion?
    private(set) var checking = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    private static let endpoint = URL(string: "https://api.github.com/repos/richardborrmann-pixel/MacFan-Adaptive/releases?per_page=100")!
    init(bundle: Bundle = .main, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let tag = (bundle.object(forInfoDictionaryKey: "MacFanAdaptiveReleaseTag") as? String).flatMap(ReleaseVersion.init)
        let shortVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let installedVersion = tag.flatMap { shortVersion == "\($0.major).\($0.minor).\($0.patch)" ? $0 : nil }
        installed = installedVersion
        #if arch(arm64)
        let config = bundle.infoDictionary ?? [:]
        let secure = config["SURequireSignedFeed"] as? Bool == true &&
            config["SUVerifyUpdateBeforeExtraction"] as? Bool == true &&
            config["SUSignedFeedFailureExpirationInterval"] as? Int == 0 &&
            config["SUAllowsAutomaticUpdates"] as? Bool == false &&
            config["SUAutomaticallyUpdate"] as? Bool == false &&
            config["SUEnableAutomaticChecks"] as? Bool == false &&
            config["SUScheduledCheckInterval"] as? Int == 86400 &&
            config["SUEnableSystemProfiling"] as? Bool == false &&
            config["SUAllowsPackageUpdates"] as? Bool == false
        sparklePolicy = secure ? installedVersion.flatMap {
            SparkleUpdatePolicy(installed: $0, buildString: config["CFBundleVersion"] as? String ?? "",
                                bundleID: bundle.bundleIdentifier, feed: config["SUFeedURL"] as? String,
                                publicKey: config["SUPublicEDKey"] as? String)
        } : nil
        #else
        sparklePolicy = nil
        #endif
        githubAutomatic = defaults.bool(forKey: "adaptiveGitHubUpdatesEnabled")
    }
    var usesSparkle: Bool { sparklePolicy != nil }
    var isLocalSparkleTest: Bool { sparklePolicy?.isLocalTest == true }
    var isAvailable: Bool {
        #if arch(arm64)
        usesSparkle
        #else
        installed != nil
        #endif
    }
    var canCheckForUpdates: Bool { isAvailable && (usesSparkle ? sparkleCanCheck : !checking) }
    var currentVersion: String { installed?.display ?? "dev" }
    var releaseURL: URL? {
        availableVersion.flatMap { URL(string: "https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases/tag/" + $0.tag) }
    }
    var automaticallyChecksForUpdates: Bool {
        get { usesSparkle ? sparkleAutomatic : githubAutomatic }
        set {
            if usesSparkle {
                guard !isLocalSparkleTest, let sparkleController else { return }
                sparkleController.updater.automaticallyChecksForUpdates = newValue
                refreshSparkleState()
            } else {
                githubAutomatic = newValue
                defaults.set(newValue, forKey: "adaptiveGitHubUpdatesEnabled")
                start()
            }
        }
    }
    func start() {
        timer?.cancel(); timer = nil
        if let policy = sparklePolicy {
            startSparkle(policy: policy)
            return
        }
        guard isAvailable, automaticallyChecksForUpdates else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let last = self.defaults.object(forKey: "adaptiveGitHubLastAttempt") as? Date ?? .distantPast
                if Date().timeIntervalSince(last) >= 86400 { await self.check() }
                do { try await Task.sleep(for: .seconds(3600)) } catch { return }
            }
        }
    }
    private func startSparkle(policy: SparkleUpdatePolicy) {
        guard sparkleController == nil else { return }
        let delegate = SparkleUpdateDelegate(policy: policy)
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: delegate, userDriverDelegate: nil)
        sparkleDelegate = delegate // Sparkle holds its delegate weakly.
        sparkleController = controller
        let updater = controller.updater
        // No system profile is sent, even if an old preference exists.
        updater.sendsSystemProfile = false
        // The isolated test bundle never performs unattended checks.
        if policy.isLocalTest { updater.automaticallyChecksForUpdates = false }
        sparkleObservations = [
            updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshSparkleState() }
            },
            updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.refreshSparkleState() }
            }
        ]
        controller.startUpdater()
        refreshSparkleState()
    }
    private func refreshSparkleState() {
        guard let updater = sparkleController?.updater else { return }
        sparkleCanCheck = updater.canCheckForUpdates
        sparkleAutomatic = updater.automaticallyChecksForUpdates
    }
    func stop() {
        timer?.cancel(); timer = nil
        sparkleObservations.forEach { $0.invalidate() }
        sparkleObservations.removeAll()
        // Do not tear down Sparkle during its own quit/install sequence.
    }
    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        if let sparkleController {
            sparkleController.checkForUpdates(nil)
            refreshSparkleState()
        } else {
            Task { await check() }
        }
    }
    func checkFromMenu(language: AppLanguage) {
        guard canCheckForUpdates else { return }
        if usesSparkle { checkForUpdates(); return }
        Task {
            await check()
            let alert = NSAlert()
            alert.messageText = language.text(statusKey)
            if let version = availableVersion { alert.informativeText = version.display }
            if let url = releaseURL {
                alert.addButton(withTitle: language.text("update.openRelease"))
                alert.addButton(withTitle: language.text("update.close"))
                if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(url) }
            } else {
                alert.addButton(withTitle: language.text("update.close"))
                alert.runModal()
            }
        }
    }
    private func check() async {
        guard let installed, !checking, !Task.isCancelled else { return }
        checking = true; statusKey = "update.checking"; availableVersion = nil
        defaults.set(Date(), forKey: "adaptiveGitHubLastAttempt")
        defer { checking = false }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        do {
            var request = URLRequest(url: Self.endpoint)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("MacFan-Adaptive", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url == Self.endpoint, data.count <= 8_000_000 else { statusKey = "update.failed"; return }
            let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
            #if arch(arm64)
            let architecture = "arm64"
            #elseif arch(x86_64)
            let architecture = "x86_64"
            #else
            let architecture = "unknown"
            #endif
            guard !Task.isCancelled else { statusKey = "update.notChecked"; return }
            availableVersion = GitHubRelease.newest(in: releases, after: installed, architecture: architecture, includesBeta: installed.beta != nil)
            statusKey = availableVersion == nil ? "update.noNewer" : "update.available"
        } catch { statusKey = Task.isCancelled ? "update.notChecked" : "update.failed" }
    }
}

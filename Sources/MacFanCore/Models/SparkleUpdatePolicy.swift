import Foundation

/// Additional policy for the selected, Sparkle-validated appcast item.
/// Sparkle remains responsible for signature verification, OS compatibility and installation.
public struct SparkleUpdatePolicy: Sendable {
    public static let productionID = "io.github.richardborrmann-pixel.MacFanAdaptive"
    public static let testID = productionID + ".SparkleTest"
    public static let productionFeed = "https://raw.githubusercontent.com/richardborrmann-pixel/MacFan-Adaptive/main/updates/appcast-arm64.xml"
    public static let productionKey = "Qq4uM66qUSNPcNZP0pSENZM2MDF9bnqDyz4eqLovcNs="
    public static let testBase = "http://localhost:8765/"
    public static let testFeed = testBase + "appcast-arm64.xml"
    private static let releases = "https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases/download/"

    public let installed: ReleaseVersion
    public let build: Int
    public let isLocalTest: Bool
    public var feed: String { isLocalTest ? Self.testFeed : Self.productionFeed }
    public var includesBeta: Bool { installed.beta != nil }

    public init?(installed: ReleaseVersion, buildString: String, bundleID: String?, feed: String?, publicKey: String?) {
        guard let build = Int(buildString), build > 0, String(build) == buildString else { return nil }
        switch bundleID {
        case Self.productionID:
            guard feed == Self.productionFeed, publicKey == Self.productionKey else { return nil }
            isLocalTest = false
        case Self.testID:
            guard feed == Self.testFeed, let publicKey, publicKey != Self.productionKey,
                  Data(base64Encoded: publicKey)?.count == 32 else { return nil }
            isLocalTest = true
        default: return nil
        }
        self.installed = installed
        self.build = build
    }

    public func permits(versionString: String, displayVersion: String, installationType: String,
                        hardware: Set<String>, url: URL?, channel: String?, hasDeltas: Bool,
                        contentLength: UInt64) -> Bool {
        guard let nextBuild = Int(versionString), nextBuild > build, String(nextBuild) == versionString,
              installationType == "application", hardware == ["arm64"], !hasDeltas,
              contentLength > 0, let url else { return false }
        if isLocalTest {
            return build == 2 && nextBuild == 3 && displayVersion == "0.7.0" && channel == "beta" &&
                url.absoluteString == Self.testBase + "MacFan-Sparkle-Test-build3-arm64.zip"
        }
        let absolute = url.absoluteString
        guard absolute.hasPrefix(Self.releases) else { return false }
        let parts = absolute.dropFirst(Self.releases.count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let target = ReleaseVersion(String(parts[0])), target > installed,
              target.beta == nil || includesBeta,
              (target.beta == nil ? channel == nil : channel == "beta"),
              displayVersion == "\(target.major).\(target.minor).\(target.patch)" else { return false }
        let stem = "MacFan-Adaptive-\(target.assetVersion)-arm64"
        return parts[1] == stem + ".zip" || parts[1] == stem + ".dmg"
    }
}

import Foundation

/// Strict project tag grammar; stable releases outrank betas of the same version.
public struct ReleaseVersion: Comparable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let beta: Int?

    public init?(_ tag: String) {
        let pattern = #"^v([0-9]+)\.([0-9]+)\.([0-9]+)(?:-adaptive-beta\.([0-9]+))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              match.range == NSRange(tag.startIndex..., in: tag) else { return nil }
        func number(_ index: Int) -> Int? {
            guard let range = Range(match.range(at: index), in: tag) else { return nil }
            let digits = String(tag[range])
            guard digits == "0" || !digits.hasPrefix("0") else { return nil }
            return Int(digits)
        }
        guard let major = number(1), let minor = number(2), let patch = number(3) else { return nil }
        let beta = number(4)
        if match.range(at: 4).location != NSNotFound && (beta == nil || beta == 0) { return nil }
        self.major = major; self.minor = minor; self.patch = patch; self.beta = beta
    }
    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.beta, rhs.beta) {
        case (let a?, let b?): return a < b
        case (nil, _?): return false
        case (_?, nil): return true
        default: return false
        }
    }
    public var tag: String { "v\(major).\(minor).\(patch)" + (beta.map { "-adaptive-beta.\($0)" } ?? "") }
    public var assetVersion: String { "\(major).\(minor).\(patch)" + (beta.map { "-beta.\($0)" } ?? "") }
    public var display: String { "\(major).\(minor).\(patch)" + (beta.map { " Beta \($0)" } ?? "") }
}

public struct GitHubRelease: Decodable, Sendable {
    public struct Asset: Decodable, Sendable {
        public let name: String
        public let state: String
        public let size: Int
    }
    public let tag_name: String
    public let draft: Bool
    public let prerelease: Bool
    public let assets: [Asset]

    public static func newest(in releases: [Self], after current: ReleaseVersion, architecture: String, includesBeta: Bool) -> ReleaseVersion? {
        guard ["arm64", "x86_64"].contains(architecture) else { return nil }
        return releases.compactMap { release -> ReleaseVersion? in
            guard !release.draft, let version = ReleaseVersion(release.tag_name), version > current,
                  release.prerelease == (version.beta != nil), includesBeta || !release.prerelease else { return nil }
            let name = "MacFan-Adaptive-\(version.assetVersion)-\(architecture).dmg"
            let names = Set(release.assets.filter { $0.state == "uploaded" && $0.size > 0 }.map(\.name))
            guard names.contains(name), names.contains(name + ".sha256") else { return nil }
            return version
        }.max()
    }
}

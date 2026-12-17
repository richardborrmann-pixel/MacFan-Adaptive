import Foundation

/// Conservative display labels only. Never used to authorize hardware writes.
public enum HardwareIdentity {
    public static func family(model: String?) -> String {
        guard let model else { return "Unknown Mac" }
        if model == "Mac17,7" { return "MacBook Pro" }
        for (prefix, label) in [("iMacPro", "iMac Pro"), ("MacBookPro", "MacBook Pro"),
                                ("MacBookAir", "MacBook Air"), ("MacBook", "MacBook"),
                                ("Macmini", "Mac mini"), ("MacPro", "Mac Pro"), ("iMac", "iMac")] {
            guard model.hasPrefix(prefix) else { continue }
            let parts = model.dropFirst(prefix.count).split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2 && parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) {
                return label
            }
        }
        // Modern generic Mac identifiers do not encode a product family.
        return "Unknown Mac"
    }

    /// Use the names reported by the OS, not assumed P/E ordering.
    public static func coreDescription(total: Int, levels: [(name: String?, count: Int)]) -> String {
        guard levels.count > 1, total > 0,
              levels.allSatisfy({ $0.count > 0 && $0.count <= total }),
              levels.reduce(0, { $0 + $1.count }) == total else { return String(total) }
        let labels = levels.enumerated().map { index, level in
            let name = level.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return "\(level.count) \(name.isEmpty ? "level \(index)" : name)"
        }
        return "\(total) (\(labels.joined(separator: ", ")))"
    }
}

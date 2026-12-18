import Foundation

/// MacFan's pages on GitHub. These links open in the browser; update checks are handled separately.
enum AppLinks {
    static let repository = URL(string: "https://github.com/richardborrmann-pixel/MacFan-Adaptive")!
    /// GitHub's template chooser: a bug report or a report of how MacFan runs on a Mac.
    static let newIssue = URL(string: "https://github.com/richardborrmann-pixel/MacFan-Adaptive/issues/new/choose")!
    static let compatibility = URL(string: "https://github.com/richardborrmann-pixel/MacFan-Adaptive/blob/main/docs/COMPATIBILITY.md")!
    static let releases = URL(string: "https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases")!
}

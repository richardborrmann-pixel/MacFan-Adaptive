import AppKit
import SwiftUI

extension View {
    /// Runs `action` while this view's window is actually on screen, and cancels it when the
    /// window closes, is hidden behind others, minimized, or (for the menu bar panel) dismissed.
    ///
    /// For work that only matters while someone can see it. `.task` alone isn't enough:
    /// a window left open behind other apps never disappears, and the menu bar panel's
    /// content isn't reliably torn down when it closes.
    func whileVisible(_ action: @escaping () async -> Void) -> some View {
        modifier(WhileVisibleModifier(action: action))
    }
}

private struct WhileVisibleModifier: ViewModifier {
    let action: () async -> Void
    @LegacyState private var isVisible = false

    func body(content: Content) -> some View {
        content
            .background(WindowVisibilityReader(isVisible: $isVisible))
            .task(id: isVisible) {
                if isVisible { await action() }
            }
    }
}

private struct WindowVisibilityReader: NSViewRepresentable {
    @Binding var isVisible: Bool

    func makeNSView(context: Context) -> VisibilityView {
        let view = VisibilityView()
        view.onChange = { isVisible = $0 }
        return view
    }

    func updateNSView(_ view: VisibilityView, context: Context) {
        view.onChange = { isVisible = $0 }
    }

    static func dismantleNSView(_ nsView: VisibilityView, coordinator: ()) {
        nsView.detach()
    }
}

private final class VisibilityView: NSView {
    var onChange: ((Bool) -> Void)?
    private var lastReported: Bool?
    private var reportPending = false
    private var detached = false

    func detach() {
        detached = true
        onChange = nil
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        // Selector-based observers are removed automatically when the view is deallocated.
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: window)
        if let newWindow, !detached {
            NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: newWindow)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        report()
    }

    @objc private func occlusionChanged(_ notification: Notification) {
        report()
    }

    private func report() {
        guard !detached, !reportPending else { return }
        reportPending = true
        // Read the current window at delivery time, not the state captured by an
        // earlier callback. A dismissed panel must not restart its visibility tasks.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.reportPending = false
            guard !self.detached else { return }
            let visible = self.window.map {
                $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible)
            } ?? false
            guard visible != self.lastReported else { return }
            self.lastReported = visible
            self.onChange?(visible)
        }
    }
}

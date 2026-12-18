import AppKit

/// Decides whether MacFan is in the Dock, and brings the main window forward.
///
/// With "Show in Dock" off, MacFan is an accessory app only while none of its windows is
/// open. An accessory app never owns the menu bar (the previous app's menus stay up while
/// MacFan's window is in front), isn't in Command-Tab, can't minimize to the Dock and has
/// nothing to click after Command-H. So while a window is open, MacFan is a regular app,
/// and it goes back to being menu-bar-only when the last one closes.
final class WindowPresenter {
    private let showsDockIcon: () -> Bool
    /// Opens the SwiftUI main window. Set by a view, the only place `openWindow` exists.
    var openMainWindowAction: (() -> Void)?
    private var observers: [NSObjectProtocol] = []
    private weak var sizedWindow: NSWindow?
    private var adjustingFrame = false
    private let frameKey = "adaptiveMainWindowFrameV1"

    private func savedFrame() -> NSRect? {
        guard let value = UserDefaults.standard.string(forKey: frameKey) else { return nil }
        let frame = NSRectFromString(value)
        guard frame.width > 0, frame.height > 0,
              [frame.minX, frame.minY, frame.width, frame.height].allSatisfy({ $0.isFinite }) else { return nil }
        return frame
    }

    private func normalWindow(_ window: NSWindow) -> Bool {
        !window.isMiniaturized && !window.isZoomed && !window.styleMask.contains(.fullScreen)
    }

    private func fit(_ frame: NSRect, in visible: NSRect, minimumSize: NSSize = .zero) -> NSRect {
        let width = min(max(frame.width, minimumSize.width), visible.width)
        let height = min(max(frame.height, minimumSize.height), visible.height)
        return NSRect(x: min(max(frame.minX, visible.minX), visible.maxX - width),
                      y: min(max(frame.minY, visible.minY), visible.maxY - height),
                      width: width, height: height)
    }

    private func minimumFrameSize(for window: NSWindow) -> NSSize {
        guard MainWindowLayout.usesWideLayout else { return .zero }
        // SwiftUI specifies the content dimensions; saved frames include the title bar.
        return window.frameRect(forContentRect: NSRect(
            x: 0, y: 0, width: MainWindowLayout.minimumWidth,
            height: MainWindowLayout.minimumHeight)).size
    }

    private func sizeMainWindowIfNeeded() {
        guard let window = mainWindow, window.isVisible, normalWindow(window),
              sizedWindow !== window,
              let screen = window.screen ?? NSScreen.main else { return }
        let saved = savedFrame()
        let targetScreen = saved.flatMap { frame in
            NSScreen.screens.max { a, b in
                let x = a.visibleFrame.intersection(frame)
                let y = b.visibleFrame.intersection(frame)
                return (x.isNull ? 0 : x.width * x.height) < (y.isNull ? 0 : y.width * y.height)
            }.flatMap { $0.visibleFrame.intersects(frame) ? $0 : nil }
        } ?? screen
        let visible = targetScreen.visibleFrame
        let minimumSize = minimumFrameSize(for: window)
        let initialWidth = MainWindowLayout.usesWideLayout
            ? window.frameRect(forContentRect: NSRect(x: 0, y: 0,
                width: MainWindowLayout.defaultWidth, height: MainWindowLayout.minimumHeight)).width
            : window.frame.width
        let width = min(max(saved?.width ?? initialWidth, minimumSize.width), visible.width)
        let height = min(max(saved?.height ?? (visible.height * 0.9).rounded(),
                             minimumSize.height), visible.height)
        let centered = NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2,
                              width: width, height: height)
        let proposed = saved.flatMap { visible.intersects($0) ? $0 : nil } ?? centered
        sizedWindow = window
        adjustingFrame = true
        window.setFrame(fit(proposed, in: visible, minimumSize: minimumSize), display: true)
        adjustingFrame = false
        rememberFrame(window)
    }

    private func rememberFrame(_ window: NSWindow) {
        guard sizedWindow === window, !adjustingFrame, normalWindow(window), window.isVisible else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: frameKey)
    }

    private func fitMainWindowToScreen() {
        guard let window = mainWindow, sizedWindow === window, normalWindow(window),
              !adjustingFrame, !window.inLiveResize, let screen = window.screen else { return }
        let frame = fit(window.frame, in: screen.visibleFrame,
                        minimumSize: minimumFrameSize(for: window))
        guard frame != window.frame else { return }
        adjustingFrame = true
        window.setFrame(frame, display: true)
        adjustingFrame = false
        rememberFrame(window)
    }

    init(showsDockIcon: @escaping () -> Bool) {
        self.showsDockIcon = showsDockIcon
    }

    /// Starts following windows as they open and close. Call once, after launch.
    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let opened = [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                      NSWindow.didDeminiaturizeNotification]
        for name in opened {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sizeMainWindowIfNeeded(); self?.update() }
            })
        }
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated { self?.update(closing: closing) }
        })
        for name in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didResizeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let changedWindow = note.object as? NSWindow
                MainActor.assumeIsolated {
                    if let window = changedWindow, !window.inLiveResize {
                        self?.rememberFrame(window)
                    }
                }
            })
        }
        for name in [NSWindow.didChangeScreenNotification, NSApplication.didChangeScreenParametersNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.fitMainWindowToScreen() }
            })
        }
        sizeMainWindowIfNeeded()
        update()
    }

    /// Applies the Dock setting to the windows open right now.
    /// - Parameter closing: a window about to close, which no longer counts.
    func update(closing: NSWindow? = nil) {
        let hasWindow = NSApp.windows.contains { $0 !== closing && Self.isAppWindow($0) }
        let wanted: NSApplication.ActivationPolicy = showsDockIcon() || hasWindow ? .regular : .accessory
        guard NSApp.activationPolicy() != wanted else { return }
        NSApp.setActivationPolicy(wanted)
        // Becoming regular doesn't hand over the menu bar by itself.
        if wanted == .regular, hasWindow { NSApp.activate() }
    }

    /// Shows the main window in front of everything, whatever state MacFan was left in:
    /// hidden with Command-H, minimized, behind other apps, or closed.
    func openMainWindow() {
        NSApp.unhide(nil)
        if let window = mainWindow, window.isMiniaturized { window.deminiaturize(nil) }
        openMainWindowAction?()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // A window SwiftUI just created appears on the next turn of the run loop.
        DispatchQueue.main.async { [weak self] in
            self?.mainWindow?.makeKeyAndOrderFront(nil)
            self?.sizeMainWindowIfNeeded()
            self?.update()
        }
    }

    private var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
    }

    /// The main window, Settings, update dialogs: titled, standalone windows. Not the menu bar
    /// panel or status item, and not sheets or alerts, which belong to a window already counted.
    static func isAppWindow(_ window: NSWindow) -> Bool {
        guard !(window is NSPanel), window.styleMask.contains(.titled), window.sheetParent == nil else { return false }
        let className = String(describing: type(of: window))
        guard !className.contains("MenuBarExtra"), !className.contains("StatusBar") else { return false }
        return window.isVisible || window.isMiniaturized
    }
}

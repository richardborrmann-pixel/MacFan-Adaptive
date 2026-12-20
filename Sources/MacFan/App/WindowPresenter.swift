import AppKit
import os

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
    private var updatePending = false
    private var screenFitPending = false
    private var openPending = false
    private var stopped = false
    private let log = Logger(subsystem: "io.github.richardborrmann-pixel.MacFanAdaptive", category: "menubar")
    private var diagnosticEvents: [String] = []
    private var labelChanges = 0

    // Fixed-size, in-memory trace. No periodic file writes or user/window titles.
    var diagnosticLines: [String] {
        diagnosticEvents + ["[menubar] Published label changes: \(labelChanges)"]
    }

    func recordDiagnostic(_ event: String) {
        if diagnosticEvents.count == 128 { diagnosticEvents.removeFirst() }
        diagnosticEvents.append("[menubar] \(Int(ProcessInfo.processInfo.systemUptime))s: \(event)")
        log.notice("\(event, privacy: .public)")
    }

    func noteLabelPublication() { labelChanges &+= 1 }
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

    private func fit(_ frame: NSRect, in visible: NSRect) -> NSRect {
        let width = min(frame.width, visible.width, 1280)
        let height = min(frame.height, visible.height)
        return NSRect(x: min(max(frame.minX, visible.minX), visible.maxX - width),
                      y: min(max(frame.minY, visible.minY), visible.maxY - height),
                      width: width, height: height)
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
        let width = min(saved?.width ?? window.frame.width, visible.width, 1280)
        let height = min(saved?.height ?? (visible.height * 0.9).rounded(), visible.height)
        let centered = NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2,
                              width: width, height: height)
        let proposed = saved.flatMap { visible.intersects($0) ? $0 : nil } ?? centered
        sizedWindow = window
        adjustingFrame = true
        window.setFrame(fit(proposed, in: visible), display: true)
        adjustingFrame = false
        rememberFrame(window)
    }

    private func rememberFrame(_ window: NSWindow) {
        guard sizedWindow === window, !adjustingFrame, normalWindow(window), window.isVisible else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: frameKey)
    }

    private func fitMainWindowToScreen() {
        guard let window = mainWindow, sizedWindow === window, window.isVisible, normalWindow(window),
              !adjustingFrame, !window.inLiveResize, let screen = window.screen else { return }
        let frame = fit(window.frame, in: screen.visibleFrame)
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
        stopped = false
        let center = NotificationCenter.default
        let opened = [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                      NSWindow.didDeminiaturizeNotification]
        for name in opened {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated {
                    guard let window, Self.isAppWindow(window) else { return }
                    self?.update()
                }
            })
        }
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let closing, Self.isStandaloneWindow(closing) else { return }
                self?.update()
            }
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
        // A window crossing displays during a drag is not a display reconfiguration.
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.recordDiagnostic("Display configuration changed; screens=\(NSScreen.screens.count)")
                self.screenFitPending = true
                self.update()
            }
        })
        recordDiagnostic("Window presenter started; screens=\(NSScreen.screens.count)")
        update()
    }

    func stop() {
        stopped = true
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        openMainWindowAction = nil
        recordDiagnostic("Window presenter stopped; label changes=\(labelChanges)")
    }

    /// Coalesce AppKit notifications and wait for the ordinary run-loop mode rather
    /// than switching activation policy from inside a window or menu callback.
    func update() {
        guard !stopped, !updatePending else { return }
        updatePending = true
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.updatePending = false
                guard !self.stopped else { return }
                self.sizeMainWindowIfNeeded()
                if self.screenFitPending {
                    self.screenFitPending = false
                    self.fitMainWindowToScreen()
                }
                self.applyDockPolicy()
            }
        }
    }

    private func applyDockPolicy() {
        guard !openPending else { return }
        let hasWindow = NSApp.windows.contains { Self.isAppWindow($0) }
        let wanted: NSApplication.ActivationPolicy = showsDockIcon() || hasWindow ? .regular : .accessory
        setPolicyIfNeeded(wanted)
        // Passive window notifications do not explicitly activate MacFan.
    }

    private func setPolicyIfNeeded(_ wanted: NSApplication.ActivationPolicy) {
        let previous = NSApp.activationPolicy()
        guard previous != wanted else { return }
        let success = NSApp.setActivationPolicy(wanted)
        recordDiagnostic("Activation policy \(previous.rawValue) -> \(wanted.rawValue); success=\(success)")
    }

    /// Explicit user action: defer opening until menu tracking has left the ordinary
    /// AppKit callback stack. Never activate in response to passive notifications.
    func openMainWindow() {
        guard !stopped, !openPending else { return }
        openPending = true
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard !self.stopped else { self.openPending = false; return }
                self.recordDiagnostic("Explicit main window request")
                self.setPolicyIfNeeded(.regular)
                NSApp.unhide(nil)
                if let window = self.mainWindow, window.isMiniaturized { window.deminiaturize(nil) }
                self.openMainWindowAction?()
                NSApp.activate()
                // A window SwiftUI just created appears on the next turn of the run loop.
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.openPending = false
                    guard !self.stopped else { return }
                    self.mainWindow?.makeKeyAndOrderFront(nil)
                    self.update()
                }
            }
        }
    }

    private var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }
    }

    /// The main window, Settings, update dialogs: titled, standalone windows. Not the menu bar
    /// panel or status item, and not sheets or alerts, which belong to a window already counted.
    static func isAppWindow(_ window: NSWindow) -> Bool {
        isStandaloneWindow(window) && (window.isVisible || window.isMiniaturized)
    }

    private static func isStandaloneWindow(_ window: NSWindow) -> Bool {
        guard !(window is NSPanel), window.styleMask.contains(.titled), window.sheetParent == nil else { return false }
        let className = String(describing: type(of: window))
        guard !className.contains("MenuBarExtra"), !className.contains("StatusBar") else { return false }
        return true
    }
}

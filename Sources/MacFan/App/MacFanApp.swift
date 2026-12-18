import AppKit
import SMCKit
import SwiftUI
import UserNotifications

@main
struct MacFanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let model = AppModel.shared

    var body: some Scene {
        Window(model.updates.isLocalSparkleTest ? "MacFan Adaptive – Sparkle Test" : "MacFan Adaptive", id: WindowID.main) {
            RootView()
                .environment(model)
                .environment(model.preferences)
                .environment(\.locale, model.preferences.language.locale)
                .frame(minWidth: MainWindowLayout.minimumWidth,
                       minHeight: MainWindowLayout.minimumHeight)
        }
        .defaultSize(width: MainWindowLayout.defaultWidth,
                     height: max(MainWindowLayout.minimumHeight, (NSScreen.main?.visibleFrame.height ?? 760) * 0.9 - 32))
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            NavigationCommands()
            CommandGroup(after: .appInfo) {
                if model.updates.isAvailable {
                    Button(model.preferences.language.text("Nach Updates suchen …")) { model.updates.checkFromMenu(language: model.preferences.language) }
                        .disabled(!model.updates.canCheckForUpdates)
                }
            }
            CommandGroup(replacing: .help) {
                Link(model.preferences.language.text("MacFan auf GitHub"), destination: AppLinks.repository)
                Link(model.preferences.language.text("Problem melden …"), destination: AppLinks.newIssue)
                Button(model.preferences.language.text("Diagnosedaten exportieren …")) { Task { await DiagnosticsExporter.export(from: model) } }
                Link(model.preferences.language.text("Getestete Macs"), destination: AppLinks.compatibility)
                Divider()
                Link(model.preferences.language.text("Versionshinweise"), destination: AppLinks.releases)
            }
        }

        MenuBarExtra {
            MenuBarPanel()
                .environment(model)
                .environment(model.preferences)
                .environment(\.locale, model.preferences.language.locale)
        } label: {
            MenuBarLabel()
                .environment(model)
                .environment(model.preferences)
                .environment(\.locale, model.preferences.language.locale)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(model)
                .environment(model.preferences)
                .environment(\.locale, model.preferences.language.locale)
        }
    }
}

/// Extra space for the four control modes on the native iMac Pro. Monitoring-only
/// Macs retain the existing dimensions, including the Apple Silicon release.
enum MainWindowLayout {
    static let usesWideLayout = HardwareControlPolicy.isAllowed
    static let minimumWidth: CGFloat = usesWideLayout ? 1120 : 760
    static let minimumHeight: CGFloat = usesWideLayout ? 760 : 520
    static let defaultWidth: CGFloat = usesWideLayout ? 1200 : 960
}

enum WindowID {
    static let main = "main"
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel.shared
        model.windows.start()
        model.start()
        // Notifications need an app bundle; `swift run` binaries have none.
        if Bundle.main.bundleIdentifier != nil { UNUserNotificationCenter.current().delegate = self }
    }

    /// Opening MacFan again from Finder, Spotlight or the Dock while it runs with no window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows else { return true }
        AppModel.shared.windows.openMainWindow()
        return false
    }

    /// Clicking a "running hot" alert shows MacFan.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { AppModel.shared.windows.openMainWindow() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.prepareForTermination()
    }

    /// Closing the window keeps MacFan in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

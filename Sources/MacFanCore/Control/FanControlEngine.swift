import Foundation
import Observation

/// Sends fan commands to whatever can execute them: the privileged helper in the app,
/// a fake in tests.
@MainActor
public protocol FanCommanding {
    var isReady: Bool { get }
    func setTarget(rpm: Double, fanIndex: Int) async throws
    func restoreSystemControl() async throws
    /// A bounded, synchronous hand-back for app termination, when async work can't finish.
    func restoreSystemControlBlocking()
}

/// Applies `CoolingPlanner` decisions to the hardware.
///
/// Fans are handed back to macOS when the user picks Automatic, during an emergency or
/// missing data, before sleep, after a failed write, and on quit. The helper independently
/// does the same if the app vanishes or goes silent.
///
/// The rules that keep that promise:
/// - `mayBeControlling` is set *before* the first write and cleared only after macOS
///   confirms it has the fans back, so no failure path loses the obligation to restore.
/// - A failed hand-back stays visible (`.failed`) and is retried on the next tick.
/// - `suspend()` invalidates any update in flight; an update checks after every `await`,
///   so no target can follow the hand-back.
@MainActor
@Observable
public final class FanControlEngine {
    public enum State: Equatable, Sendable {
        /// macOS is in charge.
        case system
        /// A part got critically hot; macOS is in charge until it cools down.
        case emergency
        /// There's no temperature data to act on; macOS is in charge.
        case noData
        /// MacFan is driving the fans at this 0…1 speed.
        case controlling(speed: Double)
        /// The chosen mode needs the helper, which isn't ready.
        case needsHelper
        case failed(String)
    }

    public private(set) var state: State = .system
    public private(set) var helperMaintenanceActive = false
    /// The temperature the curve is reacting to right now.
    public private(set) var curveTemperature: Double?
    public private(set) var adaptiveWaitingSeconds: Int?
    public private(set) var startProtectionRemaining: Int = 0
    @ObservationIgnored private let startProtectionDuration: TimeInterval
    @ObservationIgnored private let uptime: @MainActor () -> TimeInterval
    @ObservationIgnored private var startProtectionDeadline: TimeInterval

    @ObservationIgnored private var planner = CoolingPlanner()
    /// Starts `true` so a leftover manual state from a crash is cleared on the first tick.
    @ObservationIgnored private var mayBeControlling = true
    /// The initial protective hand-back is pending, but no manual state or attempted
    /// write has been observed in this session. This controls presentation only.
    @ObservationIgnored private var initialHandbackPending = true
    @ObservationIgnored private var isSuspended = false
    @ObservationIgnored private var controlFailure: String?
    @ObservationIgnored private var updateInProgress = false
    /// Bumped by `suspend()`. An update started under an older generation stops at its next `await`.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let commander: any FanCommanding

    public init(commander: any FanCommanding,
                startProtection: TimeInterval = 0,
                uptime: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.commander = commander
        self.startProtectionDuration = startProtection.isFinite ? min(max(startProtection, 0), 120) : 120
        self.uptime = uptime
        self.startProtectionDeadline = uptime() + self.startProtectionDuration
        self.startProtectionRemaining = Int(ceil(self.startProtectionDuration))
    }

    public func update(settings: CoolingSettings, snapshot: HardwareSnapshot) async {
        guard !isSuspended,
              !helperMaintenanceActive,
              !updateInProgress else { return }

        updateInProgress = true
        defer { updateInProgress = false }
        adaptiveWaitingSeconds = nil
        startProtectionRemaining = Int(ceil(max(0, min(startProtectionDuration, startProtectionDeadline - uptime()))))

        // Observe manual state even while a previous failure is latched.
        if snapshot.fans.contains(where: \.isManual) {
            mayBeControlling = true
            initialHandbackPending = false
        }

        if let failure = controlFailure {
            curveTemperature = nil
            let restored = await returnToSystem(keepingState: true)

            if settings.mode == .automatic, restored {
                controlFailure = nil
                state = .system
            } else if initialHandbackPending, !commander.isReady,
                      settings.mode == .automatic {
                // Missing helper during the initial protective hand-back is setup
                // pending, not proof of confirmed automatic control. Keep the
                // failure latch and restoration obligation intact.
                state = .needsHelper
            } else {
                state = .failed(failure)
            }

            return
        }

        guard snapshot.fans.count == 2,
              Set(snapshot.fans.map { $0.index }) == Set([0, 1])
        else {
            if await returnToSystem() {
                state = .noData
            }
            return
        }
        let started = generation

        // Keep collecting safety observations, but never issue a manual target during startup/wake protection.
        if startProtectionRemaining > 0 {
            var automatic = settings
            automatic.mode = .automatic
            _ = planner.decide(settings: automatic, snapshot: snapshot)
            curveTemperature = nil
            guard await returnToSystem(), generation == started else { return }
            state = planner.isInEmergency ? .emergency : .system
            return
        }

        let decision = planner.decide(settings: settings, snapshot: snapshot)
        if settings.mode == .curve, settings.source == .imacProComponents {
            adaptiveWaitingSeconds = planner.adaptiveWaitingSeconds
        }
        switch decision {
        case .system(let reason):
            curveTemperature = nil
            guard await returnToSystem(), generation == started else { return }
            state = switch reason {
            case .userChoice: .system
            case .emergency: .emergency
            case .noData: .noData
            }

        case .manual(let speed, let temperature):
            curveTemperature = temperature
            guard commander.isReady else {
                state = .needsHelper
                return
            }
            guard snapshot.fans.allSatisfy(\.hasKnownLimits) else {
                state = .failed("This Mac didn't report its fans' speed limits")
                await returnToSystem()
                return
            }
            mayBeControlling = true
            initialHandbackPending = false
            do {
                // Sent every tick even when unchanged: it doubles as the helper's heartbeat.
                for fan in snapshot.fans {
                    try await commander.setTarget(rpm: fan.rpm(forSpeed: speed), fanIndex: fan.index)
                    guard generation == started else { return }
                }
                state = .controlling(speed: speed)
            } catch {
                guard generation == started else { return }
                controlFailure = error.localizedDescription
                state = .failed(error.localizedDescription)
                curveTemperature = nil
                // A write may have failed halfway, leaving some fans manual.
                await returnToSystem(keepingState: true)
            }
        }
    }

    /// Blocks new fan targets during helper maintenance.
    /// The caller must keep the requested cooling mode automatic.
    public func beginHelperMaintenance() async -> Bool {
        guard !helperMaintenanceActive, !isSuspended else {
            return false
        }

        helperMaintenanceActive = true
        generation += 1
        adaptiveWaitingSeconds = nil
        curveTemperature = nil

        let deadline = ProcessInfo.processInfo.systemUptime + 12

        while updateInProgress {
            guard !isSuspended,
                  ProcessInfo.processInfo.systemUptime < deadline,
                  !Task.isCancelled else {
                endHelperMaintenance()
                return false
            }

            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                endHelperMaintenance()
                return false
            }
        }

        guard !isSuspended, !Task.isCancelled else {
            endHelperMaintenance()
            return false
        }

        // Always request a fresh, confirmed hand-back.
        mayBeControlling = true
        initialHandbackPending = false

        guard await returnToSystem(),
              !isSuspended,
              !Task.isCancelled else {
            endHelperMaintenance()
            return false
        }

        state = .system
        return true
    }

    /// Does not resume a suspended Mac.
    /// Restart protection before allowing further control decisions.
    public func restartStartProtection() {
        generation += 1
        startProtectionDeadline = uptime() + startProtectionDuration
        startProtectionRemaining = Int(ceil(startProtectionDuration))
    }

    public func endHelperMaintenance() {
        guard helperMaintenanceActive else { return }

        restartStartProtection()
        helperMaintenanceActive = false
    }

    /// Before sleep: give the fans back and stop until `resume()`.
    public func suspend() async {
        adaptiveWaitingSeconds = nil
        isSuspended = true
        generation += 1
        if await returnToSystem() {
            state = .system
        }
    }

    public func resume() {
        generation += 1
        startProtectionDeadline = uptime() + startProtectionDuration
        startProtectionRemaining = Int(ceil(startProtectionDuration))
        isSuspended = false
    }

    /// On quit. Synchronous because the process is about to exit.
    public func shutdown() {
        adaptiveWaitingSeconds = nil
        isSuspended = true
        generation += 1
        if mayBeControlling, commander.isReady {
            commander.restoreSystemControlBlocking()
        }
    }

    /// `true` once macOS confirmably has the fans, or MacFan can't have taken them.
    /// On failure the state becomes `.failed` (unless `keepingState`) and the obligation to
    /// restore remains, so the next tick tries again.
    @discardableResult
    private func returnToSystem(keepingState: Bool = false) async -> Bool {
        guard mayBeControlling else { return true }
        // Without the helper MacFan can't have written anything this session. Keep the
        // obligation so a leftover manual state is cleared once the helper is ready.
        guard commander.isReady else {
            if !keepingState {
                let message = "Helper unavailable during return to macOS"
                controlFailure = message
                state = initialHandbackPending ? .needsHelper : .failed(message)
            }
            return false
        }
        // Any actual restoration attempt must be verified, even if it fails.
        initialHandbackPending = false
        do {
            try await commander.restoreSystemControl()
            mayBeControlling = false
            return true
        } catch {
            if !keepingState {
                let message = "Couldn't give the fans back to macOS"
                controlFailure = message
                state = .failed(message)
            }
            return false
        }
    }
}

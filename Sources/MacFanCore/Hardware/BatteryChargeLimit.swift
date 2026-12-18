import Foundation

/// The format of `pmset -g battlimit` is not a stable public API. Fail closed on unknown output.
public enum BatteryChargeLimit: Equatable, Sendable {
    case unavailable, notReported, conflicting, value(Int)

    public static let choices = [80, 85, 90, 95, 100]

    public var percent: Int? {
        if case .value(let value) = self { return value }
        return nil
    }

    public var canRequestChange: Bool {
        switch self {
        case .value, .notReported: true
        case .unavailable, .conflicting: false
        }
    }

    public static func parse(_ output: String) -> Self {
        let header = "Battery level limits:"
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix(header),
              let data = String(text.dropFirst(header.count)).data(using: .utf8),
              let rows = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [[String: Any]]
        else { return .unavailable }
        func integer(_ value: Any?) -> Int? {
            if let text = value as? String { return Int(text) }
            return value as? Int
        }
        var values = Set<Int>()
        for row in rows {
            guard row["chargeSocLimitReason"] as? String == "manualChargeLimit" else { continue }
            guard let terminated = integer(row["Terminated"]), terminated == 0 || terminated == 1 else { return .unavailable }
            if terminated == 1 { continue }
            guard let value = integer(row["chargeSocLimitSoc"]), (80...100).contains(value) else { return .unavailable }
            values.insert(value)
        }
        if values.count > 1 { return .conflicting }
        return values.first.map(Self.value) ?? .notReported
    }
}

/// Invoked only by the battery screen. The native Shortcuts action is user-installed;
/// no SMC writes, elevated helper, launch agent, or automatic changes.
public actor BatteryChargeLimitService {
    public static let shortcutName = "MacFan Adaptive Charge Limit"

    public static var supportedPlatform: Bool {
        #if os(macOS) && arch(arm64)
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0))
        #else
        false
        #endif
    }

    public init() {}

    public func read() -> BatteryChargeLimit {
        guard Self.supportedPlatform,
              let output = run("/usr/bin/pmset", ["-g", "battlimit"], timeout: 4)
        else { return .unavailable }
        return BatteryChargeLimit.parse(output)
    }

    public func hasShortcut() -> Bool {
        guard Self.supportedPlatform,
              let output = run("/usr/bin/shortcuts", ["list"], timeout: 8)
        else { return false }
        return output.split(whereSeparator: \.isNewline).contains { $0 == Self.shortcutName }
    }

    /// Exactly one user-requested write; verify readback. A failed verification is not retried as a write.
    public func apply(_ value: Int) -> (confirmed: Bool, reading: BatteryChargeLimit) {
        guard Self.supportedPlatform, BatteryChargeLimit.choices.contains(value),
              read().canRequestChange, hasShortcut() else { return (false, read()) }
        let result = run("/usr/bin/shortcuts", ["run", Self.shortcutName], input: String(value), timeout: 30)
        var reading = read()
        if result != nil {
            for _ in 0..<3 where reading.percent != value {
                Thread.sleep(forTimeInterval: 0.4)
                reading = read()
            }
        }
        return (result != nil && reading.percent == value, reading)
    }

    /// Bounded subprocess execution on this actor, never on the UI actor. Files avoid pipe-buffer deadlocks.
    private func run(_ executable: String, _ arguments: [String], input: String? = nil, timeout: TimeInterval) -> String? {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("macfan-battery-" + UUID().uuidString, isDirectory: true)
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        defer { try? fm.removeItem(at: directory) }
        let outputURL = directory.appendingPathComponent("output")
        do {
            try Data().write(to: outputURL)
            let output = try FileHandle(forWritingTo: outputURL)
            defer { try? output.close() }
            let stdin = Pipe()
            defer { try? stdin.fileHandleForWriting.close() }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.standardInput = stdin
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            if let input { try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8)) }
            try stdin.fileHandleForWriting.close()
            let deadline = ProcessInfo.processInfo.systemUptime + timeout
            while process.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning {
                process.terminate()
                return nil
            }
            guard process.terminationStatus == 0 else { return nil }
            let reader = try FileHandle(forReadingFrom: outputURL)
            defer { try? reader.close() }
            let data = try reader.read(upToCount: 65_537) ?? Data()
            guard data.count <= 65_536 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch { return nil }
    }
}

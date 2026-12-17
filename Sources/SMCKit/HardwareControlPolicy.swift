import Foundation
import Darwin

/// Beta allowlist. Unknown hardware is read-only, including all Apple Silicon Macs.
public enum HardwareControlPolicy {
    public static func allows(model: String?, nativeIntel: Bool) -> Bool {
        nativeIntel && model == "iMacPro1,1"
    }

    public static var currentModel: String? {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0,
              size > 1, size <= 256 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        let result = bytes.withUnsafeMutableBytes { buffer in
            sysctlbyname("hw.model", buffer.baseAddress, &size, nil, 0)
        }
        guard result == 0, size > 1, size <= bytes.count,
              bytes[size - 1] == 0 else { return nil }
        return String(bytes: bytes.prefix(size - 1), encoding: .utf8)
    }

    public static var isAllowed: Bool {
        #if arch(x86_64)
        // Rosetta can execute x86_64 code but must never grant hardware access.
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let result = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0)
        if result == 0 && translated != 0 { return false }
        return allows(model: currentModel, nativeIntel: true)
        #else
        return false
        #endif
    }

    public static func requireAllowed() throws {
        guard isAllowed else {
            throw NSError(domain: "MacFan.HardwareControlPolicy", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Fan control is not enabled on this Mac."])
        }
    }
}

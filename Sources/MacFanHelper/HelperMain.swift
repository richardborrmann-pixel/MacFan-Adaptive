import Foundation
import MacFanXPC
import Security
import SMCKit

@main
enum HelperMain {
    static func main() {
        guard HardwareControlPolicy.isAllowed else {
            print("MacFan helper: unsupported hardware; no SMC writes performed.")
            return
        }
        let service = HelperService(clientRequirement: CodeSigningPolicy.clientRequirement())
        service.restoreSynchronously()
        service.start()

        let listener = NSXPCListener(machServiceName: HelperConstants.machServiceName)
        listener.delegate = service
        listener.resume()

        let termination = makeTerminationSource(for: service)

        withExtendedLifetime((listener, termination)) {
            dispatchMain()
        }
    }

    /// The signal source executes its callback on a background queue.
    /// Keep the callback independent of main-entry actor isolation.
    private nonisolated static func makeTerminationSource(
        for service: HelperService
    ) -> DispatchSourceSignal {
        signal(SIGTERM, SIG_IGN)

        let termination = DispatchSource.makeSignalSource(
            signal: SIGTERM,
            queue: .global()
        )

        termination.setEventHandler { @Sendable in
            service.restoreSynchronously()
            exit(EXIT_SUCCESS)
        }

        termination.resume()
        return termination
    }
}

/// Builds the code-signing requirement a client must satisfy.
///
/// When the helper is signed with a Developer ID, clients must be signed by the same team.
/// Ad-hoc builds (local development, `make app`) can only pin the bundle identifier, which
/// is weaker; release builds should always be signed. See README → Security.
enum CodeSigningPolicy {
    static func clientRequirement() -> String {
        let identifier = "identifier \"\(HelperConstants.appBundleIdentifier)\""
        guard let team = ownTeamIdentifier() else {
            let path = "/Library/PrivilegedHelperTools/io.github.richardborrmann-pixel.MacFanAdaptive.clienthash"

            guard let content = try? String(
                contentsOfFile: path,
                encoding: .utf8
            ) else {
                fatalError("Missing authorized MacFan client hash")
            }

            let hash = content.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).lowercased()

            guard hash.count == 40,
                  hash.utf8.allSatisfy({
                      (48...57).contains($0) ||
                      (97...102).contains($0)
                  })
            else {
                fatalError("Invalid authorized MacFan client hash")
            }

            return "\(identifier) and cdhash H\"\(hash)\""
        }
        return "\(identifier) and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }

    private static func ownTeamIdentifier() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &information) == errSecSuccess,
              let info = information as? [String: Any]
        else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

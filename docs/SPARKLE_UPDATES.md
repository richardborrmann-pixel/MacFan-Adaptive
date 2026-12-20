# Signed updates: Beta 3

ARM64 uses Sparkle's standard updater after application launch. The fixed project feed and public key are checked before the updater starts; the delegate also fixes the feed URL (independent of an old user-default override). Intel retains the read-only GitHub release check. Automatic checks are opt-in through the existing settings. The old GitHub-check opt-in is not migrated to Sparkle. No automatic download/installation or system profiling is enabled. Sparkle dialogs use its bundled system-language localization; the MacFan interface retains its own language setting.

## Release policy

Keep the project EdDSA private key in the Keychain; make an encrypted offline backup before public release. Never commit or distribute it. Never sign a package installer or a test archive with the production key. Sparkle 2.11.0 enforces `SUAllowsPackageUpdates=false`. Signed feeds must also match the application bundle identifier. The delegate additionally rejects appcast items not declared to be application archives. This is an additional metadata policy, not a substitute for inspecting archives and testing native installation. Only sign known-good app ZIP/DMG archives. The package is still ad-hoc signed, not notarized. Review the latest stable Sparkle release and applicable advisories before publishing. Sparkle 2.11.0 was integrated and tested during Beta 2 development. The Beta 3 Build 7 update test is pending.

Build numbers (`CFBundleVersion`) must increase globally across all published ARM64 builds, including stable releases. Do not reuse build numbers. A beta release must have a beta channel in the signed feed (`generate_appcast --channel beta`); a stable release uses the default channel (no channel). The delegate also checks the actual project tag, semantic version, build number, exact archive filename, size, ARM64 hardware requirement and the exact GitHub download URL. Full ZIP/DMG updates only; no deltas. A future stable release must have a higher build number than every previously published beta. The feed and package must be verified before publication; do not edit the signed XML without re-signing it. Use a fresh release staging directory for each build; never reuse an old archive or appcast entry for a modified bundle with the same build number. The Phase 14C test package is obsolete after this patch. Do not upload until end-to-end testing succeeds.

## Local end-to-end test (not a public release)

Quit all MacFan copies before building. Build the ARM64
release candidate and run the standalone safety checks.

Run the local update preparation script with the original
Beta 2 release ZIP and its matching SHA-256 checksum:

    bash scripts/prepare-sparkle-local-test.sh /path/to/original-beta2.zip

The script uses the original Build 2 application and the new
Build 7 application. The target copy uses isolated test build
number 3 because the original client's local update policy
explicitly permits only the transition from test build 2 to 3.
The production release remains Build 7. Both are copied into an isolated test
directory and receive a separate test bundle identifier and key.

The local HTTP feed is restricted to the loopback test setup.
Production bundle configuration and signing keys remain unchanged.

The script verifies signatures and rejects deliberately modified
ZIP and appcast files. Complete the practical update test before
public release. The isolated test does not establish full
production preference migration.

Nothing is uploaded. Never export private signing keys.

Leave the local HTTP server running and open the client copy in a second Terminal window, using the printed commands. Click the update command manually, confirm the update, then check `CFBundleVersion` on that same client path. It must be 3 and the bundle ID must still end in `.SparkleTest`. If the update fails, retain logs and stop; do not disable Gatekeeper or change system security settings. Quit the test app and stop the server with Ctrl+C. Do not install the test copy in /Applications. Build numbers 2 and 3 in the test namespace do not reserve production release build numbers. Test archives and the test key must never be published. If another copy of the isolated test app is running, quit it before starting a new test.

Keep the existing production feed unchanged until the Beta 3 artifacts are built, signed, verified and available for download. Test success does not establish notarization or compatibility on all macOS releases.

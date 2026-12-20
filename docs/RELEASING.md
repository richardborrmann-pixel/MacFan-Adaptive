# Release procedure

## Beta 3

- Version: 0.7.0
- Release tag: v0.7.0-adaptive-beta.3
- Release candidate: Build 7
- Public binary architecture: ARM64
- Intel: experimental development and hardware testing only

## Validation

1. Review and commit release changes.
2. Run Swift unit tests and the standalone safety checks.
3. Build and verify the native ARM64 application.
4. Test the actual release candidate.
5. Test the original Build 2 updater with isolated test build 3 carrying Build 7 code.
6. Verify DMG contents, signatures and SHA-256 checksums.
7. Preserve the source commit and release artifacts.

## Packaging

The signed release preparation script is:

    bash scripts/prepare-signed-release.sh

It prepares a local ARM64 release, a signed ZIP archive,
a signed appcast and a DMG in a unique release directory.

The standalone DMG script uses releases/arm64/MacFan.app
and writes to releases/dmg-beta3.

Never overwrite or reuse published release artifacts.

## Publication

Publication is a separate manual step after validation.
Do not publish an appcast referencing unavailable release assets.
Never export private signing keys.

Ad-hoc signing and Sparkle update signatures do not constitute
Developer ID signing or Apple notarization.

No automatic publishing workflow or Homebrew publication
is configured.

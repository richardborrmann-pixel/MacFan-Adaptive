# Release procedure

Public binary target: ARM64 only until Intel hardware validation. Build, run the safety checks, verify the bundle, test the actual app, and package with `scripts/build-release-dmgs.sh` from the repository root after copying the ARM64 app to `releases/arm64/MacFan.app`. The script defaults to ARM64 and writes to `releases/dmg-publication`. Do not distribute Intel packages until validated. Verify the mounted DMG, checksum, attribution and third-party notices. Ad-hoc signing is not notarization. No automatic release workflow or Homebrew publication is configured.

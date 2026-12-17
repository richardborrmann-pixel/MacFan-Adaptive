# MacFan Adaptive

Free, lightweight and multilingual macOS hardware monitoring.

**Further development by Richard Borrmann (2026).** Based on the [original MacFan project by Alvin MR and contributors](https://github.com/alvinmr/macfan). MIT licensed; see [LICENSE](LICENSE).

## Public beta — 0.7.0-adaptive-beta.1

The first intended binary release is for Apple Silicon (ARM64). The Intel build is experimental and is not offered as a public binary pending validation on real Intel hardware. The software is provided without warranty.

- Temperature, fan speed, battery and power monitoring, subject to available sensors.
- Menu bar monitoring with adaptive polling and local history.
- German, English, Spanish, French, Italian, Brazilian Portuguese and Polish.
- Unidentified sensor readings are kept separate from assigned component temperatures.
- No MacFan fan-control helper in the ARM64 application package. Fan control remains with macOS.
- The Intel source includes experimental adaptive fan control restricted to the native iMacPro1,1. Do not install its helper or use active control as part of this beta.

## Compatibility

The deployment target is macOS 14 or later; this is not a guarantee of compatibility. See [tested hardware](docs/COMPATIBILITY.md). The new bundle identity has not yet been validated on every supported system.

## Installation

When available, download the ARM64 DMG from [Releases](https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases), verify the SHA-256 checksum, and drag MacFan into Applications. This beta is ad-hoc signed, not Developer ID signed or notarized. Gatekeeper may block it. Do not disable system security protections; if you are unable to run the binary, build from reviewed source or wait for a notarized release. The app filename is still MacFan.app: do not overwrite an existing MacFan installation unless intended.

## Build and tests

On macOS with Swift 6.2 or newer and compatible Apple SDK / command line tools:

```sh
make app-arm64
swift run -c release macfan-safetycheck
bash scripts/verify-app-architecture.sh build/MacFan.app arm64
```

See [build instructions](docs/BUILDING.md). Intel cross-compilation is possible but is not a substitute for testing on Intel hardware.

## Privacy and feedback

Monitoring runs locally. Upstream automatic updates are disabled. The application opens external project links only on user action. Optional diagnostic exports and CSV logs should be reviewed before sharing. Please report hardware compatibility and bugs via [Issues](https://github.com/richardborrmann-pixel/MacFan-Adaptive/issues).

## Madidi Kullpana Ecolodge

Support our sustainable tourism project in the Bolivian Amazon: [madidi-kullpana-ecolodge.info](https://madidi-kullpana-ecolodge.info/).

## License and credits

Original copyright: Copyright (c) 2026 MacFan contributors. See the unmodified MIT license in [LICENSE](LICENSE). Further development by Richard Borrmann. Third-party dependencies retain their own licenses. The Madidi project logo is project branding; no broader trademark permission is implied.

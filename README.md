> **Experimental Intel edition — iMac Pro 2017**
>
> This branch contains the hardware-tested Intel Beta 2 source code.
> See the [Intel compatibility and build documentation](docs/INTEL.md).
> For Apple Silicon downloads, use the [main repository](https://github.com/richardborrmann-pixel/MacFan-Adaptive/tree/main).

<p align="center">
  <img src="Resources/Icon/artwork.png" width="100" alt="MacFan icon">
</p>

<h1 align="center">MacFan Adaptive</h1>
<p align="center"><strong>Native macOS hardware monitoring</strong><br>Free · Lightweight · Multilingual · Open Source</p>
<p align="center">MIT License · Apple Silicon · 0.7.0 Beta 2 · 7 languages</p>
<p align="center"><a href="https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases"><strong>Download for Apple Silicon (ARM64)</strong></a></p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots-intel/overview-dark.webp">
  <source media="(prefers-color-scheme: light)" srcset="docs/screenshots-intel/overview-light.webp">
  <img alt="MacFan Adaptive hardware monitoring overview" src="docs/screenshots-intel/overview-light.webp">
</picture>

## Download and installation

**Version 0.7.0 Beta 2 — Apple Silicon (ARM64)**

Visit the [Releases page](https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases) for the DMG and its SHA-256 checksum. Verify the checksum before installing:

```sh
shasum -a 256 -c MacFan-Adaptive-0.7.0-beta.2-arm64.dmg.sha256
```

Run the command in the directory containing both downloaded files. Open the DMG and drag MacFan into Applications. The application filename remains `MacFan.app`; do not overwrite an existing MacFan installation unless intended.

> **Beta notice:** The application is ad-hoc signed, not Developer ID signed or notarized by Apple. Gatekeeper may block it. Do not disable system security protections. If you cannot run the binary, build from reviewed source or wait for a notarized release. The software is provided without warranty.

## Features

- Live CPU, GPU, memory, storage and battery temperature readings, subject to available sensors.
- Fan speed monitoring, power consumption, battery health and CPU utilization.
- Sensor history, searchable sensor list and pinned readings.
- Menu bar monitoring with adaptive polling and local history.
- Optional temperature notifications and local CSV logging.
- Separate identification of unverified SMC readings.
- Light and dark appearance, with seven selectable interface languages.
- Battery charge limit monitoring and optional adjustment via macOS Shortcuts.
- Improved battery telemetry and adaptive window sizing.
- Cryptographically signed software updates via Sparkle 2.11.0.
- No privileged MacFan fan-control helper in the ARM64 application; fan control remains with macOS.

## Screenshots

| Sensor monitoring | Adaptive fan control |
| --- | --- |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots-intel/sensors-dark.webp"><img src="docs/screenshots-intel/sensors-light.webp" alt="Sensor monitoring" width="480"></picture> | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots-intel/fans-adaptive-dark.webp"><img src="docs/screenshots-intel/fans-adaptive-light.webp" alt="Adaptive fan control" width="480"></picture> |

[View the complete light and dark mode screenshot gallery](docs/screenshots-intel/README.md).

Screenshots were captured on an Intel iMac Pro 2017 (iMacPro1,1). Sensor availability and readings vary by hardware.

## Languages

English · Deutsch · Español · Français · Italiano · Português (Brasil) · Polski

Localization is still being expanded; some screens may not yet be fully translated.

## Compatibility and safety

The deployment target is macOS 14 or later; this is not a guarantee of compatibility. The ARM64 beta was tested on a MacBook Pro with Apple M5 Max. See [tested hardware](docs/COMPATIBILITY.md).

The automated safety-check suite passed 177 checks. These checks do not replace validation on individual Mac models. The Intel source includes experimental adaptive fan control restricted to the native iMacPro1,1. Native Intel testing was completed on an iMac Pro 2017 running macOS 15.8.4. No public Intel installer is offered at this stage. The new bundle identity has not been validated on every supported system.

## Build and tests

On macOS with Swift 6.2 or newer and compatible Apple SDK / command line tools:

```sh
make app-arm64
swift run -c release macfan-safetycheck
bash scripts/verify-app-architecture.sh build/MacFan.app arm64
```

See [build instructions](docs/BUILDING.md). Native Intel validation has been completed on the iMac Pro 2017. See the [Intel documentation](docs/INTEL.md).

## Privacy and feedback

Monitoring runs locally. Upstream updates are disabled. The ARM64 edition provides opt-in update checks via its own signed GitHub update feed. Intel supports optional GitHub release checks; downloads and installation remain manual. Sparkle updates are disabled for Intel. Download and installation require user confirmation. The application opens external project links only on user action. Review optional diagnostic exports and CSV logs before sharing. Report bugs and hardware compatibility via [Issues](https://github.com/richardborrmann-pixel/MacFan-Adaptive/issues).

---

## Madidi Kullpana Ecolodge

<a href="https://madidi-kullpana-ecolodge.info/"><img src="Resources/MadidiProjectLogo.png" width="90" alt="Madidi Kullpana Ecolodge logo"></a>

Support our sustainable tourism project in the Bolivian Amazon: [madidi-kullpana-ecolodge.info](https://madidi-kullpana-ecolodge.info/).

## License and credits

**Further development by Richard Borrmann (2026).**

Based on the [original MacFan project by Alvin MR and contributors](https://github.com/alvinmr/macfan).

Original copyright: Copyright (c) 2026 MacFan contributors. See the unmodified [MIT license](LICENSE), [attribution notices](NOTICE.md) and [Sparkle license notices](LICENSES/Sparkle-LICENSE.txt). Third-party dependencies retain their own licenses. The Madidi project logo is project branding; no broader trademark permission is implied.

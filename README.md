# MacFan Adaptive

Free, lightweight and multilingual macOS hardware monitoring.

**Further development by Richard Borrmann (2026).** Based on the [original MacFan project by Alvin MR and contributors](https://github.com/alvinmr/macfan). MIT licensed; see [LICENSE](LICENSE).

## Beta 3 — 0.7.0-adaptive-beta.3 (Build 7 release candidate)

MacFan Adaptive combines native macOS hardware monitoring with
passive learning and long-term diagnostics.

Beta 3 is currently undergoing final release validation.
Build 6 is the validated development reference; Build 7 updates
the release metadata and packaging configuration.

See the [multilingual release notes](docs/RELEASE_NOTES_BETA3.md).

### Hardware monitoring

- Temperatures, fan speeds, battery condition and power consumption.
- CPU activity, component summaries and local measurement history.
- Native menu bar monitoring and resource-conscious adaptive polling.
- Unknown or unidentified sensor readings remain separate from
  verified component temperatures.

### Selva Learning

The learning landscapes are inspired by the biodiversity of Bolivia's
Madidi National Park and the Madidi Kullpana Ecolodge project.

- Fan and cooling reference learning: growth from seed to rainforest tree.
- Battery reference learning: selectable hummingbird, Morpho butterfly
  or orchid landscapes.
- Five milestones at 0%, 25%, 50%, 75% and 100%.
- Learn from actual measurements rather than elapsed animation time.
- Unreached milestones remain hidden.
- Optional animations and support for Reduce Motion.

Learning progress represents the availability of reference measurements,
not the remaining life or health percentage of a component.

### Passive diagnostics

- Fan operating time, stopped time and speed distribution.
- Measured and requested fan speed comparisons.
- Fan stability measurements that account for startup transitions.
- Local battery capacity reference learning and historical comparisons.

These observations can help identify changes over time. They do not
provide a definitive measurement of dust, mechanical wear, battery
degradation or remaining component lifetime.

### Adaptive fan control

Active fan control is restricted to the native Intel iMac Pro
(iMacPro1,1).

Available profiles:

- Quiet
- Balanced
- Performance

The adaptive component policy observes Apple's cooling response and
may request additional cooling when its conditions are met.
It does not guarantee lower fan speeds than Apple's own control.

Safety mechanisms include startup protection, confirmed hand-back
before supported helper removal, maintenance locking and a helper
watchdog.

Apple Silicon builds provide monitoring only and do not contain the
privileged fan-control helper.

### Languages

German, English, Spanish, French, Italian, Polish and Brazilian
Portuguese.

## Screenshots

MacFan Adaptive Beta 3 on Apple Silicon.

| System overview | Hardware sensors |
| --- | --- |
| ![System overview](docs/screenshots/overview-dark.webp) | ![Hardware sensors](docs/screenshots/sensors-light.webp) |

| Fan diagnostics and Selva Learning | Battery management |
| --- | --- |
| ![Fan diagnostics under load](docs/screenshots/fans-light.webp) | ![Battery management](docs/screenshots/battery-dark.webp) |

The fan diagnostics screenshot shows a demanding workload.
Fan control remains with macOS on Apple Silicon.

**[View the complete gallery — 20 screenshots](docs/screenshots/README.md)**

## Compatibility

The deployment target is macOS 14 or later. This does not guarantee
compatibility with every Mac or every macOS version.

Beta 3 Build 6 has undergone practical validation on:

- Apple Silicon: MacBook Pro M5 Max, native ARM64.
- Intel: iMac Pro 2017 (iMacPro1,1), native x86_64.

Intel active control remains experimental. Broader compatibility and
long-term stability are not established.

See [tested hardware](docs/COMPATIBILITY.md).

## Installation

The intended public binary distribution remains ARM64 unless an
Intel release is explicitly announced.

When available, download the matching package from
[Releases](https://github.com/richardborrmann-pixel/MacFan-Adaptive/releases)
and verify its published SHA-256 checksum.

Current test builds are ad-hoc signed, not Developer ID signed or
notarized. Do not disable macOS security protections.

Intel testing requires the matching application and privileged helper.
Updates between ad-hoc signed builds may require renewed authorization
and a Mac restart.

If helper installation or authorization fails, do not bypass the
security checks. Keep fan control with macOS until the problem is resolved.

The application filename remains MacFan.app. Do not overwrite another
MacFan installation unless intended.

## Build and tests

On macOS with Swift 6.2 or newer and compatible Apple SDK / command line tools:

```sh
make app-arm64
swift run -c release macfan-safetycheck
bash scripts/verify-app-architecture.sh build/MacFan.app arm64
```

See [build instructions](docs/BUILDING.md). Intel cross-compilation is possible but is not a substitute for testing on Intel hardware.

## Privacy and feedback

Monitoring and reference learning run locally.

Measurement profiles and learning histories are stored on the Mac.
There is no automatic sharing of learned hardware profiles with other
users in this release.

The ARM64 build uses the dedicated MacFan Adaptive signed Sparkle
update infrastructure. Intel Sparkle updates remain disabled.

System profiling is disabled. Normal connection metadata may be
visible to GitHub during update checks or downloads.
External project links open on user action.

Optional diagnostic exports and CSV logs should be reviewed before
sharing.

Please report compatibility issues and bugs through
[GitHub Issues](https://github.com/richardborrmann-pixel/MacFan-Adaptive/issues).

## Madidi Kullpana Ecolodge

Support our sustainable tourism project in the Bolivian Amazon: [madidi-kullpana-ecolodge.info](https://madidi-kullpana-ecolodge.info/).

## License and credits

Original copyright: Copyright (c) 2026 MacFan contributors. See the unmodified MIT license in [LICENSE](LICENSE). Further development by Richard Borrmann. Third-party dependencies retain their own licenses. The Madidi project logo is project branding; no broader trademark permission is implied.

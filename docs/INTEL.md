# MacFan Adaptive – Intel Beta 2

## Version 0.7.0 Beta 2

Experimental Intel edition of MacFan Adaptive.

### Validated hardware

- Apple iMac Pro 2017 (iMacPro1,1)
- Intel x86_64
- macOS 15.8.4
- Swift 6.2

### Features

- Native hardware and temperature monitoring
- CPU, GPU, memory and storage sensors
- System power consumption
- Live fan speed monitoring
- Experimental adaptive fan control
- Quiet, Balanced and Performance profiles
- Apple automatic fan control
- Adaptive window sizing
- Battery section hidden on the iMac Pro
- Seven interface languages
- Light and dark appearance

### Validation

The automated safety-check suite passed 177 checks
with zero failures.

Native hardware testing confirmed communication with
the privileged helper, adaptive fan control and the
return of fan control to macOS.

### Building from source

Requires Swift 6.2 and compatible Apple development tools.

    make app-intel
    bash scripts/verify-app-architecture.sh build/MacFan.app x86_64
    swift run -c release macfan-safetycheck

### Important limitations

Active fan control is restricted to the native
iMacPro1,1 hardware model.

Other Intel Macs have not been validated.

Intel supports optional GitHub release checks; downloads and installation remain manual. Sparkle updates are disabled for Intel.

The privileged helper requires explicit authorization.

The local installer is not Developer ID signed or
notarized. No public Intel installer is provided
at this stage.

This is experimental beta software.

### License

MIT License.

Further development by Richard Borrmann (2026).

Based on MacFan by Alvin MR and contributors.

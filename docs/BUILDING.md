# Building MacFan Adaptive

Requires macOS, Swift 6.2 or newer and a compatible Apple SDK.

```sh
make app-arm64
swift run -c release macfan-safetycheck
bash scripts/verify-app-architecture.sh build/MacFan.app arm64
```

Use `make app-intel` for experimental x86_64 cross-compilation. Do not install the Intel helper for public beta testing. The build directory is shared by architectures; copy each app to a separate clean destination before another build.


## Native Intel build – iMac Pro 2017

    make app-intel
    bash scripts/verify-app-architecture.sh build/MacFan.app x86_64
    swift run -c release macfan-safetycheck

Validated hardware: iMacPro1,1, macOS 15.8.4.

177 automated safety checks passed.

Active fan control remains experimental.
Intel supports optional GitHub release checks; downloads and installation remain manual. Sparkle updates are disabled for Intel.

See [Intel documentation](INTEL.md).

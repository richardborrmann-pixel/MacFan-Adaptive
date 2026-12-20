# Building MacFan Adaptive

Requires macOS, Swift 6.2 or newer and a compatible Apple SDK.

```sh
make app-arm64
swift run -c release macfan-safetycheck
bash scripts/verify-app-architecture.sh build/MacFan.app arm64
```

Use `make app-intel` for experimental x86_64 builds.
Native Intel hardware testing is required for control validation.
The privileged helper is intended only for controlled testing on
iMacPro1,1, not public Beta 3 distribution.

The build directory is shared by architectures; copy each app to
a separate clean destination before another build.

The current default build number is 7. Build 6 remains the
hardware-validated development reference. Do not reuse a published
build number for modified release packages.

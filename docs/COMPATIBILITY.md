# Compatibility

| Hardware | Status |
|---|---|
| MacBook Pro M5 Max (Mac17,7), macOS 27.3 | Earlier ARM64 development builds tested; final publication build pending retest |
| iMac Pro 2017 (iMacPro1,1) | Beta 3 Build 6 tested natively on macOS 15.8.4; experimental active fan control |
| Other Macs | Not yet validated |

The ARM64 beta is monitoring-only. Report missing or implausible readings through Issues. The macOS 14 deployment target has not been validated on all OS versions.


## Beta 3 validation scope

- MacBook Pro M5 Max (Mac17,7): Build 6, native ARM64,
  macOS 27.3; twenty practical functional checks passed.
- iMac Pro 2017 (iMacPro1,1): Build 6, native x86_64,
  macOS 15.8.4; monitoring, helper maintenance, manual and
  adaptive fan control tested.
- Apple Silicon remains monitoring-only.
- Active Intel control remains restricted to iMacPro1,1.
- The intended public binary distribution is ARM64 only.

Testing on these machines does not establish compatibility
with all Macs or guarantee long-term stability.

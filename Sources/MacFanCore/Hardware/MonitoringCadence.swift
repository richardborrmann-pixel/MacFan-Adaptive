import Foundation

/// Read-only monitoring may slow down while no live view is visible.
/// Never change the sampling cadence of a Mac eligible for active fan control.
public enum MonitoringCadence {
    public static func interval(base: Double, allowsFanControl: Bool,
                                visible: Bool, onBattery: Bool?,
                                requiresContinuousSampling: Bool) -> Double {
        let base = base.isFinite && base > 0 ? base : 2
        guard !allowsFanControl, !visible, !requiresContinuousSampling else { return base }
        return max(base, onBattery == true ? 10 : 5)
    }

    public static func batteryInterval(monitoringInterval: Double, allowsFanControl: Bool) -> Double {
        guard !allowsFanControl, monitoringInterval.isFinite, monitoringInterval > 5 else { return 5 }
        return 30
    }
}

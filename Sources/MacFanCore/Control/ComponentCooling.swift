import Foundation

public enum ComponentCooling {

    public static func preview(
        settings: CoolingSettings,
        snapshot: HardwareSnapshot
    ) -> Double? {

        guard let temperature = effectiveTemperature(
            snapshot: snapshot
        ) else { return nil }

        return settings.activeCurve.speed(at: temperature)
    }

    public static func effectiveTemperature(
        snapshot: HardwareSnapshot
    ) -> Double? {

        let required: Set<SensorCategory> = [
            .cpu, .gpu, .memory, .storage, .power
        ]

        let readings = snapshot.readings.filter {
            $0.sensor.isIdentified && $0.celsius.isFinite
        }

        let available = Set(
            readings.map { $0.sensor.category }
        )

        guard required.isSubset(of: available) else {
            return nil
        }


        var demands: [Double] = []

        for category in required {
            guard let temperature = readings
                .filter({ $0.sensor.category == category })
                .map(\.celsius).max()
            else {
                return nil
            }

            let adjustment: Double

            switch category {
            case .cpu: adjustment = 0
            case .gpu: adjustment = 5
            case .memory: adjustment = 10
            case .storage: adjustment = 20
            case .power: adjustment = 10
            default: adjustment = 0
            }

            demands.append(
                temperature + adjustment
            )
        }

        return demands.max()
    }
}

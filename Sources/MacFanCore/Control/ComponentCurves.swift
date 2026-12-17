import Foundation

public enum ComponentCurves {

    private static let speeds: [Double] = [
        0.0, 0.182, 0.304, 0.486, 0.669, 1.0
    ]

    public static func preview(
        settings: CoolingSettings,
        snapshot: HardwareSnapshot
    ) -> Double? {

        details(settings: settings, snapshot: snapshot)?
            .map { $0.speed }.max()
    }

    public struct Demand: Sendable {
        public let category: SensorCategory
        public let temperature: Double
        public let speed: Double
    }

    public static func details(
        settings: CoolingSettings,
        snapshot: HardwareSnapshot
    ) -> [Demand]? {

        let temperatures: [SensorCategory: [Double]] = [
            .cpu:     [50, 65, 70, 75, 80, 85],
            .gpu:     [45, 60, 65, 70, 75, 85],
            .memory:  [45, 60, 65, 70, 74, 80],
            .storage: [40, 48, 52, 56, 60, 65],
            .power:   [45, 60, 65, 70, 75, 85]
        ]

        let adjustment: Double

        switch settings.preset {
        case .quiet: adjustment = 0
        case .balanced: adjustment = 3
        case .performance: adjustment = 7
        case .custom: return nil
        }

        var demands: [Demand] = []

        for (category, points) in temperatures {

            guard let temperature = snapshot.readings
                .filter({
                    $0.sensor.isIdentified &&
                    $0.sensor.category == category &&
                    SensorCatalog.isPlausible(celsius: $0.celsius)
                })
                .map(\.celsius).max()
            else {
                return nil
            }

            let curve = FanCurve(
                Array(zip(points, speeds))
            )

            demands.append(
                Demand(
                    category: category,
                    temperature: temperature,
                    speed: curve.speed(at: temperature + adjustment)
                )
            )
        }

        return demands
    }
}

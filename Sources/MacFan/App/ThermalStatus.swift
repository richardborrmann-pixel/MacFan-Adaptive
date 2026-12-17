import Foundation
import MacFanCore
import SwiftUI

/// Turns readings into one sentence a person can act on.
///
/// The headline answers "is my Mac OK?"; the detail answers "what, if anything, should I do?".
struct ThermalStatus: Equatable {
    let level: TemperatureLevel
    let headline: String
    let detail: String
    let pressure: String

    init(snapshot: HardwareSnapshot, thermalState: ProcessInfo.ThermalState, hasStarted: Bool, language: AppLanguage) {
        pressure = switch thermalState {
        case .nominal: language.text("Normal")
        case .fair: language.text("Erhöht")
        case .serious: language.text("Stark erhöht")
        case .critical: language.text("Kritisch")
        @unknown default: language.text("Unbekannt")
        }

        guard hasStarted else {
            level = .cool
            headline = language.text("Mac wird überprüft …")
            detail = language.text("Sensoren werden ausgelesen.")
            return
        }
        if thermalState == .serious || thermalState == .critical {
            level = thermalState == .critical ? .critical : max(snapshot.worstLevel, .hot)
            headline = language.text("thermal.systemPressure")
            detail = language.text("thermal.systemPressureDetail")
            return
        }
        guard snapshot.hasIdentifiedSafetyReadings else {
            level = .warm
            headline = language.text("hardware.temperatureUnavailable")
            detail = language.text("hardware.temperatureUnavailableDetail")
            return
        }

        let throttling = thermalState == .serious || thermalState == .critical
        let level = throttling ? max(snapshot.worstLevel, .hot) : snapshot.worstLevel
        let hasFans = !snapshot.isConfirmedFanless
        self.level = level

        switch (level, throttling) {
        case (_, true):
            headline = language.text("thermal.systemPressure")
            detail = language.text("thermal.systemPressureDetail")
        case (.cool, _):
            headline = language.text("Temperaturen im Normalbereich")
            detail = language.text("thermal.assignedNormal")
        case (.warm, _):
            headline = language.text("Erhöhte Temperaturen")
            detail = language.text("Die Temperaturen sind erhöht. Die Messwerte werden weiterhin überwacht.")
        case (.hot, _):
            headline = language.text("Hohe Temperaturen")
            detail = hasFans
                ? language.text("thermal.highWithFans")
                : language.text("Dieser Mac besitzt keine Lüfter. Beende nicht benötigte rechenintensive Apps und stelle ihn auf eine feste, ebene Fläche.")
        case (.critical, _):
            headline = language.text("Kritische Temperaturen")
            detail = language.text("Mindestens ein Messwert nähert sich seiner Grenze. Speichere deine Arbeit und lasse den Mac abkühlen.")
        }
    }
}

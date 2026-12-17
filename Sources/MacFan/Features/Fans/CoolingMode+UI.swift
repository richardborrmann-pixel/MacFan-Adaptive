import MacFanCore
import SwiftUI

extension CoolingMode {
    var title: LocalizedStringResource {
        switch self {
        case .automatic: "Automatik"
        case .curve: "Intelligente Lüfterkurve"
        case .fixed: "Feste Drehzahl"
        case .max: "Maximale Drehzahl"
        }
    }

    var shortTitle: LocalizedStringKey {
        switch self {
        case .automatic: "Auto"
        case .curve: "Kurve"
        case .fixed: "Fest"
        case .max: "Max"
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .automatic: "macOS übernimmt die Lüfterregelung."
        case .curve: "Temperaturabhängige Lüfterregelung."
        case .fixed: "Konstante Lüfterdrehzahl."
        case .max: "Maximale Kühlung und Lautstärke."
        }
    }

    var symbol: String {
        switch self {
        case .automatic: "leaf"
        case .curve: "chart.line.uptrend.xyaxis"
        case .fixed: "dial.medium"
        case .max: "wind"
        }
    }
}

extension CurvePreset {
    var title: LocalizedStringKey {
        switch self {
        case .quiet: "Leise"
        case .balanced: "Ausgewogen"
        case .performance: "Leistung"
        case .custom: "Benutzerdefiniert"
        }
    }
}

extension TemperatureSource {
    var title: LocalizedStringKey {
        switch self {
        case .hottestCPU: "Heißester CPU-Sensor"
        case .hottestGPU: "Heißester GPU-Sensor"
        case .hottestOverall: "Heißester Sensor"
        case .imacProComponents: "iMac Pro – Komponentenüberwachung"
        case .sensor: "Bestimmter Sensor"
        }
    }
}

extension CoolingMode {
    func localizedTitle(_ language: AppLanguage) -> String {
        switch self {
        case .automatic: language.text("Automatik")
        case .curve: language.text("Intelligente Lüfterkurve")
        case .fixed: language.text("Feste Drehzahl")
        case .max: language.text("Maximale Drehzahl")
        }
    }
}
extension CoolingMode {
    func localizedSubtitle(_ language: AppLanguage) -> String {
        switch self {
        case .automatic: language.text("macOS übernimmt die Lüfterregelung.")
        case .curve: language.text("Temperaturabhängige Lüfterregelung.")
        case .fixed: language.text("Konstante Lüfterdrehzahl.")
        case .max: language.text("Maximale Kühlung und Lautstärke.")
        }
    }
}
extension CurvePreset {
    func localizedTitle(_ language: AppLanguage) -> String {
        switch self {
        case .quiet: language.text("Leise")
        case .balanced: language.text("Ausgewogen")
        case .performance: language.text("Leistung")
        case .custom: language.text("Benutzerdefiniert")
        }
    }
}
extension TemperatureSource {
    func localizedTitle(_ language: AppLanguage) -> String {
        switch self {
        case .hottestCPU: language.text("Heißester CPU-Sensor")
        case .hottestGPU: language.text("Heißester GPU-Sensor")
        case .hottestOverall: language.text("Heißester Sensor")
        case .imacProComponents: language.text("iMac Pro – Komponentenüberwachung")
        case .sensor: language.text("Bestimmter Sensor")
        }
    }
}

extension CoolingMode {
    func localizedMenuTitle(_ language: AppLanguage) -> String {
        switch self {
        case .automatic: "Auto"
        case .curve: language.text("menu.curve")
        case .fixed: language.text("menu.fixed")
        case .max: "Max"
        }
    }
}

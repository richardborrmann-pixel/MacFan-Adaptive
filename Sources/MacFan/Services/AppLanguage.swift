import Foundation

// Explicit bundle lookup lets the settings language change without restarting.
enum AppLanguage: String, CaseIterable {
    case system, en, de, es, fr, it, ptBR = "pt-BR", pl

    var nativeName: String {
        switch self {
        case .system: "System"
        case .en: "English"
        case .de: "Deutsch"
        case .es: "Español"
        case .fr: "Français"
        case .it: "Italiano"
        case .ptBR: "Português (Brasil)"
        case .pl: "Polski"
        }
    }

    var resolved: AppLanguage {
        guard self == .system else { return self }
        for identifier in Locale.preferredLanguages {
            let code = identifier.split(separator: "-").first.map(String.init) ?? identifier
            switch code {
            case "en": return .en
            case "de": return .de
            case "es": return .es
            case "fr": return .fr
            case "it": return .it
            case "pt": return .ptBR
            case "pl": return .pl
            default: continue
            }
        }
        return .en
    }

    var locale: Locale { Locale(identifier: resolved.rawValue) }

    func sensorName(_ name: String) -> String {
        if name == "Battery" { return text("Akku") }
        for (prefix, key) in [("Memory ", "ui.memorySensor"), ("Battery ", "ui.batterySensor")] {
            if name.hasPrefix(prefix) {
                let suffix = String(name.dropFirst(prefix.count))
                if !suffix.isEmpty, suffix.allSatisfy({ $0.isASCII && $0.isNumber }) {
                    return uiFormat(key, suffix)
                }
            }
        }
        return name
    }

    func number(_ number: Int) -> String {
        number.formatted(.number.locale(locale))
    }

    func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    func uiFormat(_ key: String, _ arguments: String...) -> String {
        String(format: text(key), locale: Locale(identifier: resolved.rawValue), arguments: arguments.map { $0 as CVarArg })
    }

    func text(_ key: String) -> String {
        func lookup(_ language: AppLanguage) -> String? {
            guard let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"),
                  let bundle = Bundle(url: url) else { return nil }
            let missing = "__MACFAN_MISSING_TRANSLATION__"
            let value = bundle.localizedString(forKey: key, value: missing, table: "Localizable")
            return value == missing ? nil : value
        }
        return lookup(resolved) ?? lookup(.en) ?? key
    }
}

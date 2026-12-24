import Foundation

/// User-facing language. American English is the default; Spanish is used when it is the
/// user's preferred language, or when CHAKANA_LANG=es.
public enum Language: Sendable {
    case english, spanish

    public static let current: Language = {
        let environment = ProcessInfo.processInfo.environment
        let preferred = environment["CHAKANA_LANG"] ?? Locale.preferredLanguages.first
            ?? environment["LC_ALL"] ?? environment["LANG"] ?? "en"
        return preferred.lowercased().hasPrefix("es") ? .spanish : .english
    }()
}

/// Picks the text for the current language. English always comes first.
public func localized(_ english: String, es spanish: String) -> String {
    Language.current == .spanish ? spanish : english
}

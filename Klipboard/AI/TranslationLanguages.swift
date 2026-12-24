import Foundation
import Translation

/// Languages offered in the Translate menu. Apple's Translation works on every Mac with macOS 15.
enum TranslationLanguages {
    /// Sorted by name; empty where translation isn't available.
    static func load() async -> [Locale.Language] {
        guard #available(macOS 15.0, *) else { return [] }
        let all = await LanguageAvailability().supportedLanguages
        // Regional variants such as "French (Belgium)" would only make the menu longer.
        return all.filter { !$0.minimalIdentifier.contains("-") || $0.minimalIdentifier == "zh-TW" }
            .sorted { name(of: $0).localizedCompare(name(of: $1)) == .orderedAscending }
    }

    static func name(of language: Locale.Language) -> String {
        Locale.current.localizedString(forIdentifier: language.minimalIdentifier) ?? language.minimalIdentifier
    }
}

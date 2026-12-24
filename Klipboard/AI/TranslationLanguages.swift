import Foundation
import NaturalLanguage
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

    /// The language `text` is probably in, or nil when unsure. Without one, macOS asks the user,
    /// which it also does for plain short text such as "Good morning".
    static func source(of text: String) -> Locale.Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= 0.5 else { return nil }
        return Locale.Language(identifier: best.key.rawValue)
    }

    static func name(of language: Locale.Language) -> String {
        Locale.current.localizedString(forIdentifier: language.minimalIdentifier) ?? language.minimalIdentifier
    }
}

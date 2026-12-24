import Foundation
import NaturalLanguage

/// Finds items by what they are about, for searches that match no item word for word.
enum MeaningSearch {
    /// What search needs to know about an item, copied so ranking can run off the main thread.
    struct Document: Sendable {
        let id: UUID
        let createdAt: Date
        let text: String
    }

    static let instructions = """
    Someone describes a thing they saved and want to find again. Reply with only 6 single everyday words likely to describe that thing, including synonyms, separated by commas.
    Example: plane ticket
    flight, boarding, airline, travel, trip, seat
    """

    // ponytail: tokenizes the newest 1,000 items on every search; cache the words if that gets slow.
    static let limit = 1_000

    /// Items matching `query`, best first. Uses the model for related words when it is ready.
    static func find(_ query: String, in documents: [Document], model: TextModel, now: Date = Date()) async -> [UUID] {
        let (range, topic) = timeRange(in: query, now: now)
        let direct = words(in: topic).subtracting(fillers)
        let inRange = range.map { range in documents.filter { range.contains($0.createdAt) } }
        // Only a time was given, such as "yesterday".
        if direct.isEmpty { return (inRange ?? []).map(\.id) }
        var related = Set<String>()
        if model.isReady, let answer = try? await model.answer(instructions, topic) {
            related = words(in: answer).subtracting(fillers).subtracting(direct)
        }
        let matches = rank(inRange ?? documents, direct: direct, related: related)
        // People misremember when they copied something, so look further before giving up.
        return matches.isEmpty && inRange != nil ? rank(documents, direct: direct, related: related) : matches
    }

    /// Rare words count more, and the user's own words count twice as much as related ones.
    static func rank(_ documents: [Document], direct: Set<String>, related: Set<String>) -> [UUID] {
        let wanted = direct.union(related)
        let found = documents.map { words(in: $0.text).intersection(wanted) }
        var counts: [String: Int] = [:]
        for word in found.joined() { counts[word, default: 0] += 1 }
        let scored = zip(documents, found).map { document, words in
            (document.id, words.reduce(0.0) { sum, word in
                sum + (direct.contains(word) ? 2 : 1) * log(1 + Double(documents.count) / Double(counts[word] ?? 1))
            })
        }
        let best = scored.map(\.1).max() ?? 0
        guard best > 0 else { return [] }
        return scored.filter { $0.1 >= best * 0.4 }.sorted { $0.1 > $1.1 }.prefix(10).map(\.0)
    }

    /// Lowercased words plus their base forms, so "tickets" finds "ticket".
    static func words(in text: String) -> Set<String> {
        let text = text.prefix(2_000).lowercased()
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = text
        var words = Set<String>()
        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex, unit: .word, scheme: .lemma,
            options: [.omitPunctuation, .omitWhitespace]
        ) { lemma, range in
            words.insert(String(text[range]))
            if let base = lemma?.rawValue, !base.isEmpty { words.insert(base.lowercased()) }
            return true
        }
        return words
    }

    /// Splits a time such as "last week" off the query.
    // ponytail: English phrases only; other languages still search by topic.
    static func timeRange(in query: String, now: Date, calendar: Calendar = .current) -> (range: DateInterval?, topic: String) {
        let periods: [(String, Calendar.Component, Int)] = [
            ("today", .day, 0), ("yesterday", .day, -1),
            ("this week", .weekOfYear, 0), ("last week", .weekOfYear, -1),
            ("this month", .month, 0), ("last month", .month, -1),
        ]
        for (phrase, unit, offset) in periods {
            guard let found = query.range(of: "\\b\(phrase)\\b", options: [.regularExpression, .caseInsensitive]),
                  let day = calendar.date(byAdding: unit, value: offset, to: now) else { continue }
            return (calendar.dateInterval(of: unit, for: day), query.replacingCharacters(in: found, with: ""))
        }
        return (nil, query)
    }

    private static let fillers: Set<String> = [
        "a", "an", "the", "that", "this", "those", "these", "it", "i", "me", "my", "we", "our", "you", "your",
        "is", "are", "was", "be", "been", "do", "did", "have", "had", "get", "got", "need", "want", "find", "show",
        "copy", "copied", "save", "saved", "thing", "something", "stuff", "about", "with", "and", "or", "of", "to",
        "in", "on", "at", "for", "from", "by", "when", "where", "what", "which", "who", "some", "any", "s",
    ]
}

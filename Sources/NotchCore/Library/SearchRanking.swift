/// One thing a search can find: its name, related words and where it lives.
public struct SearchDocument: Sendable, Equatable {
    public let id: String
    public let title: String
    /// Other names for it ("Music" for Now Playing), as strong as the title.
    public let aliases: [String]
    /// Related words and other names. Weaker than the title.
    public let keywords: [String]
    /// The section and supporting text. Weakest.
    public let context: [String]

    public init(id: String, title: String, aliases: [String] = [], keywords: [String] = [], context: [String] = []) {
        self.id = id
        self.title = title
        self.aliases = aliases
        self.keywords = keywords
        self.context = context
    }
}

public struct SearchHit: Sendable, Equatable {
    public let id: String
    public let score: Double
}

public struct SearchRanking: Sendable {
    private struct IndexedDocument: Sendable {
        let id: String
        /// The title and each alias as typed words, for the whole-phrase bonus.
        let phrases: [String]
        let fields: [(words: [String], weight: Int)]
    }

    private let documents: [IndexedDocument]
    private let vocabulary: Set<String>
    private let synonyms: [Set<String>]
    private let stopWords: Set<String>

    /// Synonyms group equivalent words. Stop words are ignored unless they make up the whole query.
    public init(documents: [SearchDocument], synonyms: [[String]] = [], stopWords: [String] = []) {
        let indexed = documents.map { document in
            let names = ([document.title] + document.aliases).map(SearchWords.words(in:))
            return IndexedDocument(id: document.id, phrases: names.map { $0.joined(separator: " ") }, fields: [
                (names.flatMap { $0 }, 10),
                (document.keywords.flatMap(SearchWords.words(in:)), 7),
                (document.context.flatMap(SearchWords.words(in:)), 4)
            ])
        }
        self.documents = indexed
        vocabulary = Set(indexed.flatMap { $0.fields.flatMap(\.words) })
        self.synonyms = synonyms.map { Set($0.flatMap(SearchWords.words(in:))) }
        self.stopWords = Set(stopWords.flatMap(SearchWords.words(in:)))
    }

    /// The documents that match every typed word, best first. An empty query finds nothing.
    public func search(_ query: String) -> [SearchHit] {
        let words = SearchWords.words(in: query)
        guard !words.isEmpty else { return [] }
        let filtered = words.filter { !stopWords.contains($0) }
        let typed = filtered.isEmpty ? words : filtered
        // The phrase as typed ("the shelf") beats the same phrase without its little words ("shelf").
        let literal = words.joined(separator: " ")
        let phrase = typed.joined(separator: " ")
        let matchesByTerm = Dictionary(uniqueKeysWithValues: Set(typed).map { ($0, strengths(for: $0)) })

        let hits = documents.enumerated().compactMap { index, document -> (index: Int, score: Int)? in
            // Whole numbers keep equal scores tied regardless of the order of their terms.
            var score = 0
            for term in typed {
                let matches = matchesByTerm[term, default: [:]]
                var best = 0
                for (words, weight) in document.fields {
                    for word in words { best = max(best, (matches[word] ?? 0) * weight) }
                }
                guard best > 0 else { return nil }
                score += best
            }
            if document.phrases.contains(literal) { score += 1000 }
            else if document.phrases.contains(phrase) { score += 900 }
            else if document.phrases.contains(where: { $0.hasPrefix(literal) || $0.hasPrefix(phrase) }) { score += 500 }
            return (index, score)
        }
        // Ties keep the documents' order (`sorted` alone doesn't promise that).
        return hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
            .map { SearchHit(id: documents[$0.index].id, score: Double($0.score) / 1000) }
    }

    private func strengths(for term: String) -> [String: Int] {
        let typed = Array(term)
        // A short whole word ("ai", "key") still finds longer words, below its exact matches ("AirDrop" after "AI Usage").
        let prefixStrength = typed.count > 3 || !vocabulary.contains(term) ? 85 : 50
        var alternatives: Set<String> = []
        for group in synonyms {
            for member in group where member == term || (typed.count >= 4 && member.hasPrefix(term)) {
                alternatives.formUnion(group.subtracting([member]))
            }
        }

        var matches: [String: Int] = [:]
        for word in vocabulary {
            if word == term { matches[word] = 100 }
            else if word.hasPrefix(term) { matches[word] = prefixStrength }
            else if alternatives.contains(word) { matches[word] = 80 }
            // Only a short ending ("songs" for "song"), so "track" doesn't find "trackpad".
            else if alternatives.contains(where: { word.hasPrefix($0) && word.count - $0.count <= 2 }) { matches[word] = 68 }
            else if typed.count >= 4 && typed.first == word.first && Self.isTypo(typed, of: word) {
                matches[word] = 60
            }
        }
        return matches
    }

    private static func isTypo(_ typed: [Character], of word: String) -> Bool {
        let length = typed.count
        let limit = length >= 8 ? 2 : 1
        let candidate = Array(word.prefix(length + limit))
        guard candidate.count >= length - limit else { return false }

        // A single edit-distance row covers the allowed prefixes and any eligible whole word.
        let row = distances(from: typed, toPrefixesOf: candidate)
        let first = min(length - 1, candidate.count)
        let last = candidate.count == word.count ? candidate.count : min(candidate.count, length + 1)
        return row[first...last].contains { $0 <= limit }
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let right = Array(b)
        return distances(from: Array(a), toPrefixesOf: right)[right.count]
    }

    private static func distances(from a: [Character], toPrefixesOf b: [Character]) -> [Int] {
        var previous = Array(0...b.count)
        var older = previous
        var current = previous
        for i in a.indices {
            current[0] = i + 1
            for j in b.indices {
                current[j + 1] = min(previous[j + 1] + 1, current[j] + 1, previous[j] + (a[i] == b[j] ? 0 : 1))
                if i > 0 && j > 0 && a[i] == b[j - 1] && a[i - 1] == b[j] {
                    current[j + 1] = min(current[j + 1], older[j - 1] + 1)
                }
            }
            swap(&older, &previous)
            swap(&previous, &current)
        }
        return previous
    }
}

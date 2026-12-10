import Foundation

/// Finding notes by what's in them. Every word you type has to appear somewhere in the note (in any
/// order), ignoring upper and lower case and accents, so "cafe groc" finds "Groceries … Café".
public struct NotesSearch: Equatable, Sendable {
    /// The words typed, without spaces or repeats.
    public let terms: [String]
    public let scope: NotesSearchScope

    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    public init(_ query: String, scope: NotesSearchScope = .titleAndText) {
        var terms: [String] = []
        for word in query.split(whereSeparator: \.isWhitespace).map(String.init)
        where !terms.contains(where: { $0.compare(word, options: Self.options) == .orderedSame }) {
            terms.append(word)
        }
        self.terms = terms
        self.scope = scope
    }

    /// Nothing typed (or only spaces): every note shows.
    public var isEmpty: Bool { terms.isEmpty }

    /// Whether a note has every word, in its title (titles only) or anywhere in it.
    public func matches(_ note: Note) -> Bool {
        guard !isEmpty else { return true }
        let text = scope == .titlesOnly ? note.title : note.text
        return terms.allSatisfy { text.range(of: $0, options: Self.options) != nil }
    }

    /// The notes that match, in the order given (so pinned notes stay first). `keeping` stays in even
    /// when it no longer matches: the note you're writing in shouldn't vanish mid-sentence.
    public func filter(_ notes: [Note], keeping kept: Note.ID? = nil) -> [Note] {
        guard !isEmpty else { return notes }
        return notes.filter { $0.id == kept || matches($0) }
    }

    /// Where the typed words appear in some text, in order, with overlapping ones joined.
    public func ranges(in text: String) -> [Range<String.Index>] {
        guard !isEmpty, !text.isEmpty else { return [] }
        var found: [Range<String.Index>] = []
        for term in terms {
            var start = text.startIndex
            while start < text.endIndex,
                  let range = text.range(of: term, options: Self.options, range: start..<text.endIndex) {
                found.append(range)
                start = range.upperBound
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = []
        for range in found {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// The same places as `ranges(in:)`, as `NSRange`s for AppKit text views. A titles-only search marks
    /// only the note's title, since that's all it looked at.
    public func nsRanges(in text: String) -> [NSRange] {
        guard !isEmpty, !text.isEmpty else { return [] }
        let source = text as NSString
        let length = source.length
        // Swift searches NSString-backed text through Foundation. Keep Swift's grapheme-aware
        // search for native Unicode strings, where the two search engines can disagree.
        if text.isContiguousUTF8,
           text.utf8.count != length || !terms.allSatisfy({ $0.utf8.allSatisfy { $0 < 0x80 } }) {
            return scopedRanges(in: text).map { NSRange($0, in: text) }
        }
        var found: [NSRange] = []
        for term in terms {
            var start = 0
            while start < length {
                let match = source.range(of: term, options: Self.options,
                                         range: NSRange(location: start, length: length - start))
                guard match.location != NSNotFound, match.length > 0 else { break }
                found.append(match)
                start = NSMaxRange(match)
            }
        }
        guard !found.isEmpty else { return [] }

        found.sort { $0.location < $1.location }
        var merged: [NSRange] = []
        for match in found {
            if let last = merged.last, match.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, match)
            } else {
                merged.append(match)
            }
        }
        guard scope == .titlesOnly else { return merged }
        guard let title = titleRange(in: text) else { return [] }
        let line = NSRange(title, in: text)
        return merged.filter { $0.location >= line.location && NSMaxRange($0) <= NSMaxRange(line) }
    }

    /// `ranges(in:)`, kept to the title (the first line with text) for a titles-only search.
    func scopedRanges(in text: String) -> [Range<String.Index>] {
        guard scope == .titlesOnly else { return ranges(in: text) }
        guard let line = titleRange(in: text) else { return [] }
        return ranges(in: text).filter { $0.lowerBound >= line.lowerBound && $0.upperBound <= line.upperBound }
    }

    private func titleRange(in text: String) -> Range<String.Index>? {
        let title = Note(text: text, created: .distantPast).title
        return title.isEmpty ? nil : text.range(of: title)
    }

    /// A one-line preview that starts just before the first match, so a word deep in a long note shows
    /// in its row instead of being cut off at the end. Starts at a word, with "…" in front.
    /// When `maxLength` is given, caps the returned prefix so off-screen tail text isn't scanned or highlighted,
    /// while never cutting through the first matched term.
    public func snippet(of preview: String, lead: Int = 24, maxLength: Int? = nil) -> String {
        guard scope == .titleAndText, !isEmpty, !preview.isEmpty else {
            return Self.capped(preview, to: maxLength)
        }
        let first = terms.compactMap { preview.range(of: $0, options: Self.options) }
            .min { $0.lowerBound < $1.lowerBound }
        guard let first else { return Self.capped(preview, to: maxLength) }
        let offset = preview.distance(from: preview.startIndex, to: first.lowerBound)
        guard offset > lead else { return Self.capped(preview, to: maxLength, through: first.upperBound) }
        var start = preview.index(first.lowerBound, offsetBy: -20)
        if let space = preview[start..<first.lowerBound].firstIndex(where: \.isWhitespace) {
            start = preview.index(after: space)
        }
        return "…" + Self.capped(preview[start...], to: maxLength, through: first.upperBound)
    }

    private static func capped<S: StringProtocol>(_ text: S, to maxLength: Int?, through minEnd: S.Index? = nil) -> String {
        guard let maxLength, var end = text.index(text.startIndex, offsetBy: maxLength, limitedBy: text.endIndex) else {
            return String(text)
        }
        if let minEnd, minEnd > end { end = min(minEnd, text.endIndex) }
        return String(text[..<end])
    }

    /// Splits text into runs, each marked as a match or not, for drawing highlights.
    public func runs(in text: String) -> [(text: Substring, isMatch: Bool)] {
        var runs: [(text: Substring, isMatch: Bool)] = []
        var cursor = text.startIndex
        for range in scopedRanges(in: text) {
            if cursor < range.lowerBound { runs.append((text[cursor..<range.lowerBound], false)) }
            runs.append((text[range], true))
            cursor = range.upperBound
        }
        if cursor < text.endIndex { runs.append((text[cursor...], false)) }
        return runs
    }
}

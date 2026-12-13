import Foundation
import SwiftUI

/// Filtering recent copies in the Shelf's Clipboard row (#149). Every word you type has to appear
/// somewhere in the copy's text, link URL, or file name (in any order), ignoring case and accents.
public struct ShelfClipboardSearch: Equatable, Sendable {
    /// The typed words, without spaces or repeats.
    public let terms: [String]

    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    public init(_ query: String) {
        var terms: [String] = []
        for word in query.split(whereSeparator: \.isWhitespace).map(String.init)
        where !terms.contains(where: { $0.compare(word, options: Self.options) == .orderedSame }) {
            terms.append(word)
        }
        self.terms = terms
    }

    /// Nothing typed (or only spaces): every copy shows.
    public var isEmpty: Bool { terms.isEmpty }

    /// The text a copy is searched against: full text, full link URL, or file name.
    public static func searchableText(for entry: ShelfClipboardEntry) -> String {
        switch entry.item.kind {
        case .text(let text): text
        case .link(let url): url.absoluteString
        case .file: entry.item.displayName
        }
    }

    /// Whether a copy has every typed word.
    public func matches(_ entry: ShelfClipboardEntry) -> Bool {
        guard !isEmpty else { return true }
        let text = Self.searchableText(for: entry)
        return terms.allSatisfy { text.range(of: $0, options: Self.options) != nil }
    }

    /// Matching copies, pinned first, keeping each group's newest-first order.
    public func filter(_ entries: [ShelfClipboardEntry]) -> [ShelfClipboardEntry] {
        guard !isEmpty else { return entries }
        let matched = entries.filter(matches)
        return matched.filter(\.isPinned) + matched.filter { !$0.isPinned }
    }

    /// Where the typed words appear in `text`, in order, with overlapping ranges joined.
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

    /// Splits `text` into matched and unmatched runs for drawing highlights.
    public func runs(in text: String) -> [(text: Substring, isMatch: Bool)] {
        var runs: [(text: Substring, isMatch: Bool)] = []
        var cursor = text.startIndex
        for range in ranges(in: text) {
            if cursor < range.lowerBound { runs.append((text[cursor..<range.lowerBound], false)) }
            runs.append((text[range], true))
            cursor = range.upperBound
        }
        if cursor < text.endIndex { runs.append((text[cursor...], false)) }
        return runs
    }

    /// The label shown under a tile: normally `displayName`, or a short snippet starting near the first
    /// match when a word matched deeper in copied text or a URL's path so the 2-line tile never clips it.
    public func displayText(for entry: ShelfClipboardEntry) -> String {
        let name = entry.item.displayName
        guard !isEmpty else { return name }
        if let matchInName = ranges(in: name).first,
           name.distance(from: name.startIndex, to: matchInName.lowerBound) <= 12 {
            return name
        }
        let full = Self.searchableText(for: entry)
        guard let first = terms.compactMap({ full.range(of: $0, options: Self.options) })
            .min(by: { $0.lowerBound < $1.lowerBound }) else { return name }
        let offset = full.distance(from: full.startIndex, to: first.lowerBound)
        let prefix: String
        let start: String.Index
        if offset > 6 {
            let lookback = full.index(first.lowerBound, offsetBy: -6)
            if let space = full[lookback..<first.lowerBound].lastIndex(where: \.isWhitespace) {
                start = full.index(after: space)
            } else {
                start = first.lowerBound
            }
            // Word joiner keeps SwiftUI from stranding "…" alone on line 1 before a long token.
            prefix = "…\u{2060}"
        } else {
            start = full.startIndex
            prefix = ""
        }
        let end = max(
            full.index(start, offsetBy: 60, limitedBy: full.endIndex) ?? full.endIndex,
            first.upperBound
        )
        let slice = full[start..<end].replacingOccurrences(of: "\n", with: " ")
        return prefix + slice.trimmingCharacters(in: .whitespaces)
    }

    /// `text` with matched words marked by a soft white background and full white foreground, matching Notes search.
    public func highlighted(_ text: String) -> AttributedString {
        guard !isEmpty else { return AttributedString(text) }
        var result = AttributedString()
        for run in runs(in: text) {
            var part = AttributedString(String(run.text))
            if run.isMatch {
                part.backgroundColor = .white.opacity(0.25)
                part.foregroundColor = .white
            }
            result += part
        }
        return result
    }

    /// "2 of 8 copies": how many copies a search found, out of all of them.
    public static func matchesText(_ shown: Int, of total: Int) -> String {
        total == 1
            ? String(localized: "\(shown) of 1 copy", comment: "Shelf clipboard: search results out of one copy")
            : String(localized: "\(shown) of \(total) copies", comment: "Shelf clipboard: how many copies a search found, out of all")
    }
}

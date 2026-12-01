import AppKit
import SwiftUI
import Testing
@testable import ModuleNotes
@testable import NotesCore

@MainActor
struct NotesTextViewTests {
    func makeView() -> NotesTextView {
        NotesTextView(
            initialText: { "" },
            selection: .constant(NSRange()),
            accessibilityLabel: "Note text",
            isFocused: false,
            shouldFocus: { false },
            onFocus: {},
            onEdit: { _ in },
            search: nil
        )
    }

    final class ScanCount {
        var value = 0
    }

    func scanCounting(_ count: ScanCount) -> (String, NotesSearch?) -> [NSRange] {
        { text, search in
            count.value += 1
            return search?.nsRanges(in: text) ?? []
        }
    }

    @Test func unchangedTextAndSearchScanOnce() {
        let coordinator = makeView().makeCoordinator()
        let text = "Pancakes\n" + String(repeating: "A pancake note. ", count: 100)
        let search = NotesSearch("pancake")
        let expected = search.nsRanges(in: text)
        let scans = ScanCount()
        let scan = scanCounting(scans)

        for _ in 0..<20 {
            #expect(coordinator.highlightMatches(in: text, search: search, scan: scan) == expected)
        }
        #expect(scans.value == 1)
    }

    @Test func typingInvalidatesCachedHighlights() {
        let coordinator = makeView().makeCoordinator()
        let search = NotesSearch("pancake")
        let textView = NSTextView()
        textView.string = "pancake"
        let scans = ScanCount()
        let scan = scanCounting(scans)

        #expect(coordinator.highlightMatches(in: textView.string, search: search, scan: scan).count == 1)
        textView.string = "a pancake"
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: textView))

        #expect(coordinator.textRevision == 1)
        #expect(coordinator.highlightMatches(in: textView.string, search: search, scan: scan) == [NSRange(location: 2, length: 7)])
        #expect(scans.value == 2)
    }

    @Test func scopeAndClearArePartOfTheHighlightCacheKey() {
        let coordinator = makeView().makeCoordinator()
        let text = "Pancake place\nA pancake in the text"
        let scans = ScanCount()
        let scan = scanCounting(scans)
        let all = NotesSearch("pancake", scope: .titleAndText)
        let titles = NotesSearch("pancake", scope: .titlesOnly)

        #expect(coordinator.highlightMatches(in: text, search: all, scan: scan).count == 2)
        #expect(coordinator.highlightMatches(in: text, search: titles, scan: scan) == [NSRange(location: 0, length: 7)])
        #expect(coordinator.highlightMatches(in: text, search: titles, scan: scan).count == 1)
        #expect(scans.value == 2)
        #expect(coordinator.highlightMatches(in: text, search: nil, scan: scan).isEmpty)
        #expect(coordinator.highlightMatches(in: text, search: nil, scan: scan).isEmpty)
        #expect(scans.value == 3)
    }

    @Test func titleHighlightEndsAtTheCaretAfterACompleteCharacter() throws {
        let textView = NSTextView(usingTextLayoutManager: false)
        textView.string = "\n 👩‍💻 👍🏽\n👍🏽"
        let search = NotesSearch("👍🏽", scope: .titlesOnly)
        let matches = makeView().makeCoordinator().highlightMatches(in: textView.string, search: search)
        try #require(matches == [NSRange(location: 8, length: 4)])

        let first = try #require(matches.first)
        let caret = NSRange(location: NSMaxRange(first), length: 0)
        textView.setSelectedRange(caret)
        NotesTextView.highlight(matches, in: textView)
        let layout = try #require(textView.layoutManager)
        #expect(layout.temporaryAttributes(atCharacterIndex: NSMaxRange(first) - 1, effectiveRange: nil)[.backgroundColor] != nil)
        #expect(layout.temporaryAttributes(atCharacterIndex: NSMaxRange(first) + 1, effectiveRange: nil)[.backgroundColor] == nil)
        #expect(textView.selectedRange() == NSRange(location: 12, length: 0))
    }
}

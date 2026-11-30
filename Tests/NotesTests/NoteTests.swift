import Foundation
import Testing
@testable import NotesCore

struct NoteTests {
    let created = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func titleUsesTheFirstNonBlankLineWithEveryLineEnding() {
        func title(_ text: String) -> String {
            Note(text: text, created: created).title
        }
        #expect(title("") == "")
        #expect(title("   \t") == "")
        #expect(title("\n  \t\nFirst line\nSecond") == "First line")
        #expect(title("  Spaced title  \r\nBody") == "Spaced title")
        #expect(title("\u{85}\u{2028}\u{2029}Unicode title\u{2028}Body") == "Unicode title")
    }

    @Test func previewStillUsesNonBlankLinesAfterTheTitle() {
        let note = Note(text: "\nTitle\r\n  \n Body one \u{2028}Body two", created: created)
        #expect(note.title == "Title")
        #expect(note.preview == "Body one Body two")
    }

    @Test func titlesOnlySearchUsesTheFirstNonBlankLine() {
        let note = Note(text: " \nGroceries\r\nMaple syrup", created: created)
        #expect(NotesSearch("groc", scope: .titlesOnly).matches(note))
        #expect(!NotesSearch("syrup", scope: .titlesOnly).matches(note))
    }
}

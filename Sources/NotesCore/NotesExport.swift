import Foundation

/// A note going out as a file (Send to Shelf, issue #146): its name comes from the note's title.
public enum NotesExport {
    /// Longer titles are cut here, so the file name stays readable on a Shelf tile and in Finder.
    public static let maxNameLength = 60

    /// "Meeting notes.md": the note's first line, made safe for a file name, or "Untitled.md".
    public static func fileName(for note: Note) -> String {
        fileName(title: note.title)
    }

    static func fileName(title: String) -> String {
        // Slashes and colons separate folders (Finder shows a colon as a slash); control characters
        // and line breaks have no place in a name. Each becomes a space, and runs of spaces become one.
        var cleaned = String.UnicodeScalarView()
        for scalar in title.unicodeScalars {
            let breaks = scalar == "/" || scalar == ":" || CharacterSet.controlCharacters.contains(scalar)
                || CharacterSet.newlines.contains(scalar)
            cleaned.append(breaks ? (" " as Unicode.Scalar) : scalar)
        }
        var name = String(cleaned).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        if name.count > maxNameLength {
            name = String(name.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
        }
        // A leading dot would hide the file; trailing dots and spaces trip up some apps.
        while name.hasPrefix(".") { name.removeFirst() }
        while name.hasSuffix(".") || name.hasSuffix(" ") { name.removeLast() }
        name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = String(localized: "Untitled", comment: "Notes: the file name of a note sent to the Shelf with no usable title") }
        return name + ".md"
    }
}

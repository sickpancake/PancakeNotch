import Foundation
import Testing
@testable import ModuleNotes
@testable import NotchCore
@testable import NotesCore

/// Issue #160: a note's row in the large Home widget opens Notes on that note.
@MainActor
struct NotesWidgetTests {
    let layout = NotchLayout(geometry: .simulated(in: CGRect(x: 0, y: 0, width: 1512, height: 982)))

    /// Three notes, Home open, and the setting that opens a new note each time.
    private func setUp(opensNewNote: Bool) -> (NotchViewModel, NotesModule, [Note.ID]) {
        let suite = "NotesWidgetTests-\(UUID().uuidString)"
        let settings = NotesSettings(defaults: UserDefaults(suiteName: suite) ?? .standard)
        let store = NotesStore(directory: nil)
        let ids = ["Launch checklist", "Ideas", "Books to read"].compactMap { store.add($0, source: .dropped)?.id }
        let module = NotesModule(store: store, settings: settings)
        module.usesGlobalFind = false
        let model = NotchViewModel(layout: layout, state: .expanded, arrangement: ModuleArrangement())
        model.modules = [module]
        model.toggleHome()
        #expect(model.showsHome)
        settings.opensNewNote = opensNewNote
        return (model, module, ids)
    }

    @Test(arguments: [false, true])
    func rowOpensThatNoteAndNoNewOne(opensNewNote: Bool) {
        let (model, module, ids) = setUp(opensNewNote: opensNewNote)
        module.openFromHome(ids[1])
        #expect(model.selectedModule === module && model.showsModule)
        #expect(module.selectedNote?.id == ids[1])
        #expect(module.store.notes.count == 3)
        #expect(module.clickedNoteID == nil)
    }

    @Test
    func rowClearsASearchThatHidesTheNote() {
        let (model, module, ids) = setUp(opensNewNote: false)
        module.setQuery("Books")
        module.openFromHome(ids[0])
        #expect(module.query.isEmpty)
        #expect(module.selectedNote?.id == ids[0])
        #expect(model.showsModule)
    }

    @Test
    func deletedNoteOpensNotesAsTheCardDoes() {
        let (model, module, ids) = setUp(opensNewNote: true)
        module.store.delete(ids[1])
        module.openFromHome(ids[1])
        #expect(model.showsModule)
        // The card's path: the setting opens a new note.
        #expect(module.store.notes.count == 3)
        #expect(module.selectedNote?.text.isEmpty == true)
    }

    @Test
    func cardStillOpensANewNoteWhenTheSettingSaysSo() {
        let (model, module, _) = setUp(opensNewNote: true)
        model.openFromHome(.notes)
        #expect(module.selectedNote?.text.isEmpty == true)
    }
}

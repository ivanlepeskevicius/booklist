import Testing
import Foundation
import SwiftUI
import SwiftData
@testable import booklist

private typealias Tag = booklist.Tag

@Suite("RichNote")
struct RichNoteTests {

    private let note = "Bold, italic, red, link, plain"

    private var formatted: AttributedString {
        var text = AttributedString(note)
        if let range = text.range(of: "Bold") { text[range].font = .system(size: 40).bold() }
        if let range = text.range(of: "italic") { text[range].font = .title.italic() }
        if let range = text.range(of: "red") { text[range].foregroundColor = .red }
        if let range = text.range(of: "link") { text[range].link = URL(string: "https://apple.com") }
        if let range = text.range(of: "plain") { text[range].font = .system(size: 30) }
        return text
    }

    private func runs(_ text: AttributedString) -> [(text: String, size: CGFloat?, bold: Bool, italic: Bool, link: URL?)] {
        text.runs.map { run in
            let resolved = run.font?.resolve(in: EnvironmentValues().fontResolutionContext)
            return (String(text[run.range].characters), resolved?.pointSize,
                    resolved?.isBold ?? false, resolved?.isItalic ?? false, run.link)
        }
    }

    @Test("Bold and italic survive; sizes come from where the note is shown")
    func roundTripUsesDisplaySize() throws {
        let data = try #require(RichNote.data(for: formatted))
        let shown = runs(RichNote.text(note: note, formatted: data, base: .system(size: 11)))

        let bold = try #require(shown.first { $0.text == "Bold" })
        #expect(bold.bold && !bold.italic && bold.size == 11)
        let italic = try #require(shown.first { $0.text == "italic" })
        #expect(italic.italic && !italic.bold && italic.size == 11)
        #expect(shown.first { $0.text.contains("plain") }?.size == nil)   // plain size dropped, inherits
        #expect(shown.first { $0.text == "link" }?.link == URL(string: "https://apple.com"))
    }

    @Test("Palette colours and highlights survive; other colours (e.g. pasted) are dropped")
    func colours() throws {
        var text = AttributedString("red black marked odd")
        if let range = text.range(of: "red") { text[range].foregroundColor = .red }
        if let range = text.range(of: "black") { text[range].foregroundColor = .black }
        if let range = text.range(of: "marked") { text[range].backgroundColor = RichNote.highlights[0].color }
        if let range = text.range(of: "odd") { text[range].backgroundColor = .black }
        let data = try #require(RichNote.data(for: text))
        let shown = RichNote.text(note: "red black marked odd", formatted: data, base: .body)
        func run(_ word: String) -> AttributedString.Runs.Run? {
            shown.runs.first { String(shown[$0.range].characters) == word }
        }
        #expect(run("red")?.foregroundColor == .red)
        #expect(shown.runs.allSatisfy { $0.foregroundColor != .black && $0.backgroundColor != .black })
        #expect(run("marked")?.backgroundColor == RichNote.highlights[0].color)
    }

    @Test("Editor removes colours outside the palette")
    func editorColourConstraint() {
        var container = AttributeContainer()
        container.foregroundColor = .black
        container.backgroundColor = RichNote.highlights[1].color
        NoteFormattingDefinition().constrain(&container)
        #expect(container.foregroundColor == nil)
        #expect(container.backgroundColor == RichNote.highlights[1].color)
    }

    @Test("Existing plain notes come through the editor unchanged and gain no formatting",
          arguments: ["Plain note", "Line 1\nLine 2\n\n", "Windows\r\nline", "Emoji 👩🏽‍💻🇦🇷 and accents: ñ é ü",
                      "• already a bullet\n- dash", "  leading and trailing spaces  ", "עברית mixed RTL", ""])
    func plainNotesUnchanged(_ plain: String) {
        let edited = RichNote.text(note: plain, formatted: nil, base: .body)
        #expect(String(edited.characters) == plain)
        #expect(RichNote.data(for: edited) == nil)   // opening Edit and closing writes nothing new
    }

    @Test("Underline and strikethrough survive")
    func lineStyles() throws {
        var text = AttributedString("under strike")
        if let range = text.range(of: "under") { text[range].underlineStyle = .single }
        if let range = text.range(of: "strike") { text[range].strikethroughStyle = Text.LineStyle(pattern: .dot) }   // any style → single line
        let data = try #require(RichNote.data(for: text))
        let shown = RichNote.text(note: "under strike", formatted: data, base: .body)
        #expect(shown.runs.contains { $0.underlineStyle != nil && String(shown[$0.range].characters) == "under" })
        #expect(shown.runs.contains { $0.strikethroughStyle != nil && String(shown[$0.range].characters) == "strike" })
    }

    @Test("A note without formatting stores nothing extra")
    func plainStoresNil() {
        var text = AttributedString("just text")
        text.font = .system(size: 20)   // a size alone isn't formatting
        #expect(RichNote.data(for: text) == nil)
    }

    @Test("Same note encodes to the same bytes (unchanged notes aren't rewritten)")
    func deterministic() {
        #expect(RichNote.data(for: formatted) == RichNote.data(for: formatted))
    }

    @Test("Formatting that no longer matches the note falls back to plain text")
    func staleFormattingIgnored() throws {
        let data = try #require(RichNote.data(for: formatted))
        let shown = RichNote.text(note: "Changed by sync", formatted: data, base: .body)
        #expect(String(shown.characters) == "Changed by sync")
        #expect(shown.runs.allSatisfy { $0.font == nil && $0.link == nil })
    }

    @Test("Unreadable data falls back to plain text")
    func corruptData() {
        let shown = RichNote.text(note: "Note", formatted: Data("nope".utf8), base: .body)
        #expect(String(shown.characters) == "Note")
    }

    @Test("Editor constraint keeps bold but resets the font size")
    func editorConstraint() throws {
        var container = AttributeContainer()
        container.font = .system(size: 50).bold().italic()
        NoteFormattingDefinition().constrain(&container)
        let font = try #require(container.font).resolve(in: EnvironmentValues().fontResolutionContext)
        #expect(font.isBold && font.isItalic)
        #expect(font.pointSize == Font.body.resolve(in: EnvironmentValues().fontResolutionContext).pointSize)
    }

    @Test("Formatting goes through sync/backup snapshots and restores")
    func syncRoundTrip() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let source = ModelContext(try ModelContainer(for: Bookmark.self, Folder.self, Tag.self, SmartFolder.self, configurations: config))
        let bookmark = Bookmark(title: "T", url: "https://example.com", note: note)
        bookmark.noteFormatted = RichNote.data(for: formatted)
        source.insert(bookmark)
        try source.save()

        let snapshot = try SyncService.buildSnapshot(context: source)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(SyncService.SyncData.self, from: encoder.encode(snapshot))

        let target = ModelContext(try ModelContainer(for: Bookmark.self, Folder.self, Tag.self, SmartFolder.self,
                                                     configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        try SyncService.restore(syncData: decoded, context: target)
        let restored = try #require(try target.fetch(FetchDescriptor<Bookmark>()).first)
        #expect(restored.note == note)
        #expect(restored.noteFormatted == bookmark.noteFormatted)
    }

    @Test("Snapshots from before formatted notes still decode")
    func oldSnapshotDecodes() throws {
        let json = """
        {"id":"\(UUID().uuidString)","title":"T","url":"https://example.com","note":"Old",
         "imageURLs":[],"itemType":"bookmark","dateAdded":"2026-10-01T00:00:00Z",
         "isPinned":false,"isRead":false,"tagIDs":[]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snap = try decoder.decode(SyncService.BookmarkSnap.self, from: Data(json.utf8))
        #expect(snap.note == "Old")
        #expect(snap.noteFormatted == nil)
    }
}

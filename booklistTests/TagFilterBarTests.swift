import Testing
import Foundation
@testable import booklist

private typealias Tag = booklist.Tag

@Suite("TagFilterBar.split")
struct TagFilterBarTests {

    private let design = Tag(name: "design", color: "#E74C3C")
    private let music = Tag(name: "music", color: "#3498DB")
    private let unusedTag = Tag(name: "someday", color: "#2ECC71")

    @Test("Tags on items in the view filter; every other tag is listed below")
    func usedAndUnused() {
        let split = TagFilterBar.split([design, music, unusedTag], usedIn: [design.id], selected: [])
        #expect(split.used.map(\.name) == ["design"])
        #expect(split.unused.map(\.name) == ["music", "someday"])
    }

    @Test("A selected tag stays in the used group even if nothing here has it, so it can be turned off")
    func selectedStaysUsed() {
        let split = TagFilterBar.split([design, music], usedIn: [], selected: [music.id])
        #expect(split.used.map(\.name) == ["music"])
        #expect(split.unused.map(\.name) == ["design"])
    }

    @Test("Every tag appears exactly once, in the original order")
    func noDuplicatesOrLosses() {
        let all = [design, music, unusedTag]
        let split = TagFilterBar.split(all, usedIn: [design.id, unusedTag.id], selected: [design.id])
        #expect(split.used.map(\.name) == ["design", "someday"])
        #expect((split.used + split.unused).count == all.count)
    }

    @Test("A library with no tags in use lists them all as other tags")
    func nothingUsed() {
        let split = TagFilterBar.split([design, music], usedIn: [], selected: [])
        #expect(split.used.isEmpty)
        #expect(split.unused.count == 2)
    }
}

@Suite("TagPickerField.matching")
struct TagPickerMatchingTests {
    private let tags = [Tag(name: "design"), Tag(name: "Inspiration"), Tag(name: "tool")]

    @Test("With nothing typed, every tag is listed — none hidden behind typing")
    func emptySearchListsAll() {
        #expect(TagPickerField.matching(tags, search: "").map(\.name) == ["design", "Inspiration", "tool"])
    }

    @Test("Typing filters by any part of the name, ignoring case")
    func filters() {
        #expect(TagPickerField.matching(tags, search: "SPIR").map(\.name) == ["Inspiration"])
        #expect(TagPickerField.matching(tags, search: "o").map(\.name) == ["Inspiration", "tool"])
        #expect(TagPickerField.matching(tags, search: "zzz").isEmpty)
    }

    @Test("No longer capped at 6 suggestions")
    func noCap() {
        let many = (1...30).map { Tag(name: "tag\($0)") }
        #expect(TagPickerField.matching(many, search: "tag").count == 30)
    }
}

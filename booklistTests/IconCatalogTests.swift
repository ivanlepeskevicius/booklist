import Testing
import AppKit
@testable import booklist

/// Runs against the real bundled IconCatalog.json (tests are hosted in the app).
@Suite("IconCatalog")
struct IconCatalogTests {
    let catalog = IconCatalog.shared

    @Test("The bundled catalogue loads with thousands of symbols and emoji")
    func loads() {
        let symbolCount = Set(catalog.symbolSections.flatMap(\.items)).count
        let emojiCount = catalog.emojiSections.flatMap(\.items).count
        #expect(symbolCount > 5000)
        #expect(emojiCount > 1500)
    }

    @Test("No section lists the same icon twice (duplicate grid IDs break SwiftUI)")
    func noDuplicatesWithinSections() {
        // Apple's data once listed camera.filters under "editing" twice; the generator must
        // de-duplicate, or the picker's LazyVGrid gets duplicate IDs.
        for section in catalog.symbolSections {
            let dupes = Dictionary(grouping: section.items, by: { $0 }).filter { $0.value.count > 1 }.keys
            #expect(dupes.isEmpty, "\(section.title) repeats: \(dupes.sorted())")
        }
        for section in catalog.emojiSections {
            let dupes = Dictionary(grouping: section.items, by: \.emoji).filter { $0.value.count > 1 }.keys
            #expect(dupes.isEmpty, "\(section.title) repeats: \(dupes.sorted())")
        }
    }

    @Test("Every suggested symbol exists in the catalogue")
    func suggestedSymbolsExist() {
        let missing = IconPickerView.suggestedSymbols.filter { !catalog.containsSymbol($0) }
        #expect(missing.isEmpty, "Missing: \(missing)")
    }

    @Test("Every symbol in the catalogue renders on this macOS (no blank cells in the picker)")
    func symbolsRender() {
        let all = Set(catalog.symbolSections.flatMap(\.items))
        let blank = all.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        #expect(blank.isEmpty, "\(blank.count) don't render, e.g. \(blank.sorted().prefix(10))")
    }

    @Test("Localized duplicates (.ar, .hi, .rtl…) are filtered out")
    func noLocalizedVariants() {
        let all = Set(catalog.symbolSections.flatMap(\.items))
        #expect(!all.contains("0.circle.ar"))
        #expect(all.contains("0.circle"))
    }

    @Test("Search matches symbol names")
    func searchByName() {
        #expect(catalog.searchSymbols("folder").contains("folder"))
    }

    @Test("Search matches Apple's keywords (currency → dollarsign)")
    func searchByKeyword() {
        #expect(catalog.searchSymbols("currency").contains("dollarsign"))
    }

    @Test("Search by an old, renamed name finds the current symbol (doc → document)")
    func searchByAlias() {
        #expect(catalog.searchSymbols("doc").contains("document"))
        #expect(catalog.canonicalSymbol("doc") == "document")
        #expect(catalog.canonicalSymbol("folder") == "folder")
    }

    @Test("Search results have no duplicates even though symbols sit in several categories")
    func searchNoDuplicates() {
        let results = catalog.searchSymbols("arrow")
        #expect(results.count == Set(results).count)
    }

    @Test("Emoji with capitals in their name are searchable (flags, Christmas tree)")
    func emojiSearchIgnoresCase() {
        #expect(catalog.searchEmoji("christmas").map(\.emoji).contains("🎄"))
        #expect(catalog.searchEmoji("spain").map(\.emoji).contains("🇪🇸"))
        #expect(catalog.searchEmoji("santa").map(\.emoji).contains("🎅"))
    }

    @Test("A query inside an old name doesn't match (playa ≠ airplayaudio)")
    func oldNamesMatchFromWordStart() {
        #expect(!catalog.searchSymbols("playa").contains { $0.hasPrefix("airplay") })
        #expect(catalog.searchSymbols("airplayaudio").contains("airplay.audio"))
    }

    @Test("Matches inside unrelated words are dropped when better matches exist")
    func insideWordHitsOnlyAsLastResort() {
        let results = catalog.searchSymbols("art")
        #expect(results.contains("paintpalette"))
        #expect(!results.contains("heart"))                 // "art" inside "heart"
        #expect(!results.contains("airplane.departure"))
    }

    /// The bundled file as generated, before `forSystem` adapts it to this Mac.
    private func rawCatalog() throws -> IconCatalog {
        let url = try #require(Bundle.main.url(forResource: "IconCatalog", withExtension: "json"))
        return try JSONDecoder().decode(IconCatalog.self, from: Data(contentsOf: url))
    }

    @Test("On the deployment target, newer symbols are hidden and renamed ones keep their old name")
    func catalogueOnDeploymentTarget() throws {
        let raw = try rawCatalog()
        let old = raw.forSystem(OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0))
        let symbols = Set(old.symbolSections.flatMap(\.items))
        let newer = Set(raw.symbolMinimumOS.keys)
        #expect(symbols.isDisjoint(with: newer), "Symbols newer than 26.4 offered on 26.4")
        #expect(symbols.contains("airplane.ticket"))
        #expect(symbols.contains("building.columns"))
        #expect(!symbols.contains("airplane.ticket.perforated"))
        #expect(old.canonicalSymbol("airplane.ticket") == "airplane.ticket")
        #expect(old.searchSymbols("ticket").contains("airplane.ticket"))
        #expect(old.symbolAliases.values.allSatisfy { !newer.contains($0) }, "An alias points at a hidden symbol")
    }

    @Test("On macOS 27, renamed symbols appear under their new name only")
    func catalogueOnNewerSystem() throws {
        let raw = try rawCatalog()
        let new = raw.forSystem(OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 0))
        let symbols = Set(new.symbolSections.flatMap(\.items))
        #expect(symbols.contains("airplane.ticket.perforated"))
        #expect(!symbols.contains("airplane.ticket"))
        #expect(new.canonicalSymbol("airplane.ticket") == "airplane.ticket.perforated")
    }

    @Test("Emoji are searchable by name")
    func emojiSearch() {
        let results = catalog.searchEmoji("dog").map(\.emoji)
        #expect(results.contains("🐶"))
        #expect(catalog.searchEmoji("pizza").map(\.emoji).contains("🍕"))
    }

    @Test("Skin-tone variants are skipped to keep the grid manageable")
    func noSkinTones() {
        #expect(!catalog.emojiSections.flatMap(\.items).contains { $0.name.contains("skin tone") })
    }

    @Test("Empty search returns nothing (the full catalogue is shown instead)")
    func emptySearch() {
        #expect(catalog.searchSymbols("   ").isEmpty)
        #expect(catalog.searchEmoji("").isEmpty)
    }

    // MARK: - Search by meaning (tester: "clock" missed the alarm clock, "instrument" the piano)

    private func top(_ query: String, _ count: Int) -> [String] {
        Array(catalog.searchSymbols(query).prefix(count))
    }

    @Test("\"clock\" finds the alarm clock and the clock first, not clockwise arrows")
    func clockFindsAlarm() {
        let results = top("clock", 12)
        #expect(results.contains("alarm"))
        #expect(results.contains("clock"))
        #expect(!results.contains { $0.contains("clockwise") })
    }

    @Test("\"instrument\" / \"instruments\" find the piano and guitars")
    func instrumentFindsPiano() {
        for query in ["instrument", "instruments"] {
            let results = top(query, 8)
            #expect(results.contains("pianokeys"), "\(query): \(results)")
            #expect(results.contains("guitars"), "\(query): \(results)")
        }
    }

    @Test("Everyday words find the obvious icons", arguments: [
        ("money", "dollarsign"), ("travel", "airplane"), ("shopping", "cart"), ("work", "briefcase"),
        ("food", "fork.knife"), ("animal", "dog"), ("health", "pills"), ("school", "graduationcap"),
        ("sport", "dumbbell"), ("idea", "lightbulb"),
    ])
    func everydayWords(_ query: String, _ expected: String) {
        let results = top(query, 15)
        #expect(results.contains(expected), "\(query): \(results)")
    }

    @Test("Spanish words work, with or without accents", arguments: [
        ("reloj", "alarm"), ("música", "pianokeys"), ("musica", "pianokeys"), ("dinero", "dollarsign"),
        ("viaje", "airplane"), ("casa", "house"), ("libro", "book"), ("comida", "fork.knife"),
    ])
    func spanishWords(_ query: String, _ expected: String) {
        #expect(top(query, 15).contains(expected), "\(query)")
    }

    @Test("Meaning reaches symbols no list covers (animal → tortoise, piano → pianokeys)")
    func meaningLongTail() {
        #expect(catalog.searchSymbols("tortoise").first == "tortoise")
        #expect(top("animal", 60).contains("tortoise"))
        #expect(top("piano", 3).contains("pianokeys"))   // compound name split: piano + keys
    }

    /// The tester's real folder names (tester: "for most of my folders there's no icon").
    /// Each must show the expected icon among the first results; SF Symbols has no icon for
    /// pants or rugs, so those get the nearest ones (hanger, sofa).
    @Test("Folder names from the tester find a fitting icon first", arguments: [
        ("Laundry", "washer"), ("Cleaning Supplies", "bubbles.and.sparkles"), ("Solar", "sun.max"),
        ("Tops", "tshirt"), ("Dresses", "figure.stand.dress"), ("Skirts", "figure.stand.dress"),
        ("Pants", "hanger"), ("Sweatpants", "hanger"), ("Underwear", "hanger"),
        ("Plugins & VSTs", "pianokeys"), ("Rugs and Carpets", "sofa"), ("Lighting", "lamp.ceiling"),
        ("Home and Interior Design", "sofa"), ("Future Home", "house"), ("Coats", "coat"),
        ("Clothes", "tshirt"), ("Shoes", "shoe"), ("Books", "book"), ("Tools", "hammer"), ("DIY", "hammer"),
    ])
    func testerFolderNames(_ folder: String, _ expected: String) {
        #expect(top(folder, 5).contains(expected), "\(folder): \(top(folder, 5))")
    }

    @Test("A word that is also a concept's icon shows that icon first (sun → sun.max, not clouds)")
    func ownIconFirst() {
        #expect(catalog.searchSymbols("sun").first == "sun.max")
        #expect(catalog.searchSymbols("clock").first == "clock")
    }

    @Test("Joining words in folder names don't match everything (\"and\", \"&\")")
    func stopWordsIgnored() {
        // "and" used to match every symbol with "and" in its name (1,025 results).
        let both = catalog.searchSymbols("Rugs and Carpets").count
        #expect(both <= catalog.searchSymbols("rugs").count + catalog.searchSymbols("carpets").count)
        #expect(!top("Plugins & VSTs", 10).contains { $0.hasPrefix("widget") })
    }

    @Test("Multi-word folder names find emoji by their words (Cleaning Supplies, Rugs and Carpets)")
    func emojiMultiWord() {
        #expect(catalog.searchEmoji("Fancy Dresses").map(\.emoji).contains("👗"))
        #expect(catalog.searchEmoji("Jeans and Pants").map(\.emoji).contains("👖"))
    }

    @Test("Half-typed words still find icons (\"clo\" → clock, \"pian\" → pianokeys)")
    func partialWords() {
        #expect(top("clo", 30).contains("clock"))
        #expect(top("pian", 5).contains("pianokeys"))
    }

    @Test("Every icon word in the everyday-words list matches a real symbol")
    func conceptIconsExist() {
        let names = catalog.symbolSections.flatMap(\.items)
        let parts = Set(names.flatMap { name in name.split(separator: ".").prefix(2).map(String.init) })
        let fullNames = Set(names)
        for concept in IconSearch.concepts {
            for icon in concept.icons {
                // A word is a name's first or second part; a dotted value is a whole symbol name.
                #expect(icon.contains(".") ? fullNames.contains(icon) : parts.contains(icon), "No symbol named \(icon)…")
            }
        }
    }

    @Test("Emoji are found by meaning too (instrument → 🎸)")
    func emojiByMeaning() {
        #expect(catalog.searchEmoji("instrument").map(\.emoji).contains("🎸"))
        #expect(catalog.searchEmoji("🍕").map(\.emoji) == ["🍕"])
    }

    @Test("A search is fast enough to run on every keystroke")
    func searchSpeed() {
        _ = catalog.searchSymbols("warmup")   // first use builds the index
        let start = Date()
        for query in ["c", "cl", "clo", "cloc", "clock", "instrument", "money", "travel", "animal", "x"] {
            _ = catalog.searchSymbols(query)
            _ = catalog.searchEmoji(query)
        }
        #expect(Date().timeIntervalSince(start) < 1.0)
    }
}

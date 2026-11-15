import Foundation

/// Every SF Symbol (available on the deployment target) and every emoji, loaded from
/// `Resources/IconCatalog.json`. The file is generated from Apple's system symbol catalogue
/// and the Unicode emoji list by `scripts/generate_icon_catalog.py` — re-run it after a
/// macOS/Xcode update to pick up new symbols.
nonisolated struct IconCatalog: Decodable {
    struct SymbolSection: Decodable {
        let title: String
        let items: [String]
    }

    struct Emoji: Decodable, Hashable {
        let emoji: String
        let name: String
    }

    struct EmojiSection: Decodable {
        let title: String
        let items: [Emoji]
    }

    let symbolSections: [SymbolSection]
    /// Apple's search keywords per symbol ("dollarsign" → ["currency", …]).
    let symbolKeywords: [String: [String]]
    /// Renamed symbols, old name → current name ("doc" → "document").
    let symbolAliases: [String: String]
    let emojiSections: [EmojiSection]

    private enum CodingKeys: String, CodingKey {
        case symbolSections, symbolKeywords, symbolAliases, emojiSections
    }

    /// Built on the first search (splitting names, loading the word embedding), not at launch.
    private final class SearchBox: @unchecked Sendable {
        let lock = NSLock()
        var search: IconSearch?
    }
    private let searchBox = SearchBox()

    private var search: IconSearch {
        searchBox.lock.withLock {
            if let search = searchBox.search { return search }
            var seen = Set<String>()
            let symbols = symbolSections.flatMap(\.items).filter { seen.insert($0).inserted }
            let search = IconSearch(symbols: symbols, keywords: symbolKeywords,
                                    emojiNames: allEmoji.map(\.name))
            searchBox.search = search
            return search
        }
    }

    private var allEmoji: [Emoji] { emojiSections.flatMap(\.items) }

    /// Decoded on first use (static lets are lazy), so app launch doesn't pay for it.
    static let shared = load()

    static func load(from bundle: Bundle = .main) -> IconCatalog {
        guard let url = bundle.url(forResource: "IconCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(IconCatalog.self, from: data)
        else {
            return IconCatalog(symbolSections: [], symbolKeywords: [:], symbolAliases: [:], emojiSections: [])
        }
        return catalog
    }

    /// The current name for a symbol saved under an old name, so it matches in the picker.
    func canonicalSymbol(_ name: String) -> String {
        symbolAliases[name] ?? name
    }

    func containsSymbol(_ name: String) -> Bool {
        symbolSections.contains { $0.items.contains(name) }
    }

    /// Symbols for `query`, best first — by everyday word, name, meaning, or old (renamed) name.
    /// See `IconSearch`.
    func searchSymbols(_ query: String) -> [String] {
        let q = IconSearch.normalize(query)
        guard !q.isEmpty else { return [] }
        var results = search.symbols(matching: q)
        let found = Set(results)
        let renamed = Set(symbolAliases.filter { $0.key.contains(q) }.values).subtracting(found)
        results += renamed.sorted()
        return results
    }

    /// Emoji whose Unicode name contains `query` ("dog" → 🐶 dog face, 🐕 dog, 🌭 hot dog…),
    /// then emoji with a similar meaning ("instrument" → 🎸 guitar).
    func searchEmoji(_ query: String) -> [Emoji] {
        let q = IconSearch.normalize(query)
        guard !q.isEmpty else { return [] }
        let emoji = allEmoji
        if let exact = emoji.first(where: { $0.emoji == query.trimmingCharacters(in: .whitespaces) }) {
            return [exact]
        }
        return search.emoji(matching: q).map { emoji[$0] }
    }
}

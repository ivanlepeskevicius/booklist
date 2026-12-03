import Foundation

/// Every SF Symbol this macOS version has and every emoji, loaded from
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
    /// Symbols newer than the deployment target → the macOS version they need ("27.0").
    let symbolMinimumOS: [String: String]
    /// Symbols renamed after the deployment target, new name → the old name older systems
    /// still have ("airplane.ticket.perforated" → "airplane.ticket").
    let symbolFallbacks: [String: String]
    let emojiSections: [EmojiSection]

    private enum CodingKeys: String, CodingKey {
        case symbolSections, symbolKeywords, symbolAliases, symbolMinimumOS, symbolFallbacks, emojiSections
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
            return IconCatalog(symbolSections: [], symbolKeywords: [:], symbolAliases: [:],
                               symbolMinimumOS: [:], symbolFallbacks: [:], emojiSections: [])
        }
        return catalog.forSystem(ProcessInfo.processInfo.operatingSystemVersion)
    }

    /// The catalogue as `version` can draw it: newer symbols are dropped, or shown under their
    /// old name when they were only renamed, so the picker never offers a blank icon.
    func forSystem(_ version: OperatingSystemVersion) -> IconCatalog {
        func isAvailable(_ name: String) -> Bool {
            guard let minimum = symbolMinimumOS[name] else { return true }
            let parts = minimum.split(separator: ".").compactMap { Int($0) }
            return (version.majorVersion, version.minorVersion) >= (parts.first ?? 0, parts.dropFirst().first ?? 0)
        }
        /// What to show for `name` here: itself, its old name, or nothing.
        func shown(_ name: String) -> String? {
            isAvailable(name) ? name : symbolFallbacks[name]
        }

        let sections = symbolSections.compactMap { section -> SymbolSection? in
            var seen = Set<String>()
            let items = section.items.compactMap(shown).filter { seen.insert($0).inserted }
            return items.isEmpty ? nil : SymbolSection(title: section.title, items: items)
        }
        var keywords: [String: [String]] = [:]
        for (name, words) in symbolKeywords {
            if let target = shown(name) { keywords[target, default: []] += words }
        }
        var aliases: [String: String] = [:]
        for (old, new) in symbolAliases {
            if let target = shown(new), target != old { aliases[old] = target }
        }
        return IconCatalog(symbolSections: sections, symbolKeywords: keywords, symbolAliases: aliases,
                           symbolMinimumOS: [:], symbolFallbacks: [:], emojiSections: emojiSections)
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
        // Old names match from the start of a name part, like current ones: "playa" must not
        // find AirPlay through its old name "airplayaudio".
        let renamed = Set(symbolAliases.filter { old, _ in
            old.split(separator: ".").contains { $0.hasPrefix(q) }
        }.values).subtracting(found)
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

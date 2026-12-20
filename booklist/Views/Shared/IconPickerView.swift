import SwiftUI

// MARK: - Helper (module-internal so FolderRowView / FolderFormView can use it)

/// Returns true when `s` is an SF Symbol name (all-ASCII), false for emoji or other Unicode.
/// Check `FolderIcon.symbolName` first: the picker's symbols are ASCII too.
func isSFSymbolName(_ s: String) -> Bool {
    !s.isEmpty && s.unicodeScalars.allSatisfy(\.isASCII)
}

/// How a folder's icon is stored in `Folder.icon`: one of the picker's symbols (since 1.9 (4)) as
/// "tabler:<name>" (Assets.xcassets/Tabler) or "extra:<name>" (Assets.xcassets/Extras, icons
/// from other sets — see scripts/icon_extras.txt), an SF Symbol name (folders made before
/// that keep theirs), or an emoji. Symbol names are unique across both asset folders.
enum FolderIcon {
    private static let tablerPrefix = "tabler:"
    private static let extraPrefix = "extra:"

    static func stored(_ symbol: String, isExtra: Bool) -> String {
        (isExtra ? extraPrefix : tablerPrefix) + symbol
    }

    /// "Tabler/shirt" or "Extras/violin" — the image's name in the asset catalog.
    static func assetName(_ symbol: String, isExtra: Bool) -> String {
        (isExtra ? "Extras/" : "Tabler/") + symbol
    }

    /// "shirt" for "tabler:shirt", "violin" for "extra:violin"; nil for SF Symbols and emoji.
    static func symbolName(_ icon: String) -> String? {
        if icon.hasPrefix(tablerPrefix) { return String(icon.dropFirst(tablerPrefix.count)) }
        if icon.hasPrefix(extraPrefix) { return String(icon.dropFirst(extraPrefix.count)) }
        return nil
    }

    /// The bundled image for a stored symbol, or nil if this version doesn't have it
    /// (chosen with a newer version on another Mac, then synced).
    static func image(_ icon: String) -> Image? {
        guard let name = symbolName(icon) else { return nil }
        let asset = assetName(name, isExtra: icon.hasPrefix(extraPrefix))
        return NSImage(named: asset) == nil ? nil : Image(asset)
    }
}

/// A folder's icon, whichever kind it is, in `color` (emoji keep their own colours).
/// Unknown symbols fall back to a plain folder rather than drawing nothing.
struct FolderIconImage: View {
    let icon: String
    var color: Color = .primary

    var body: some View {
        if FolderIcon.symbolName(icon) != nil {
            (FolderIcon.image(icon) ?? Image(systemName: "folder"))
                .foregroundStyle(color)
        } else if icon.isEmpty || isSFSymbolName(icon) {
            // A symbol from a newer macOS (chosen on another Mac, then synced) would draw nothing.
            Image(systemName: icon.isEmpty || NSImage(systemSymbolName: icon, accessibilityDescription: nil) == nil
                  ? "folder" : icon)
                .foregroundStyle(color)
        } else {
            Text(icon)
        }
    }
}

// MARK: - IconPickerView

/// A button that shows the current icon and opens a searchable symbol / emoji
/// picker popover when tapped.
struct IconPickerView: View {
    @Binding var selectedIcon: String

    @State private var isShowingPopover = false
    @State private var search = ""

    var body: some View {
        HStack(spacing: 12) {
            Button {
                isShowingPopover.toggle()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                        .frame(width: 48, height: 48)
                    iconView(selectedIcon.isEmpty ? "folder" : selectedIcon, size: 22, color: .accentColor)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose icon")
            .popover(isPresented: $isShowingPopover) {
                IconGridPopover(selectedIcon: $selectedIcon, search: $search) {
                    isShowingPopover = false
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(selectedIcon.isEmpty ? "folder" : (FolderIcon.symbolName(selectedIcon) ?? selectedIcon))
                    .font(.callout)
                Text("Tap the icon to change")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Folder-friendly picks shown first, above the full catalogue (picker symbol names).
    static let suggestedSymbols = [
        "folder", "archive", "file", "bookmark", "star", "heart", "tag", "flag",
        "pin", "home", "briefcase", "shopping-cart", "shopping-bag", "gift", "book", "school",
        "bulb", "sparkles", "world", "plane", "tools-kitchen-2", "coffee", "music", "photo",
        "movie", "device-gamepad-2", "palette", "hammer", "leaf", "paw", "shirt", "sofa",
    ]
}

// MARK: - Shared icon rendering helper

/// Renders a folder icon (Tabler, SF Symbol or emoji) at `size`.
func iconView(_ icon: String, size: CGFloat, color: Color = .primary) -> some View {
    FolderIconImage(icon: icon, color: color)
        .font(.system(size: size))
}

// MARK: - Picker mode

private enum PickerMode: String, CaseIterable {
    case symbols = "Symbols"
    case emoji   = "Emoji"
}

// MARK: - Grid cell identity

/// A grid cell keyed by section + value. The same symbol can sit in several sections
/// (Suggested, a themed section like Music, and its Tabler category),
/// and a LazyVGrid needs IDs unique across *all* its sections, not just within one.
private struct GridCell<Value: Hashable>: Identifiable {
    let section: String
    let value: Value
    var id: some Hashable { [AnyHashable(section), AnyHashable(value)] }

    static func cells(_ values: [Value], in section: String) -> [GridCell] {
        values.map { GridCell(section: section, value: $0) }
    }
}

// MARK: - Popover

private struct IconGridPopover: View {
    @Binding var selectedIcon: String
    @Binding var search: String
    let onSelect: () -> Void

    @State private var mode = PickerMode.symbols
    @State private var customEmoji = ""
    @State private var category = Self.suggestedTitle

    private static let suggestedTitle = "Suggested"
    private let catalog = IconCatalog.shared
    private let columns = Array(repeating: GridItem(.fixed(44), spacing: 6), count: 8)

    private var categoryTitles: [String] {
        [Self.suggestedTitle] + catalog.symbolSections.map(\.title)
    }

    /// One category at a time (or search results), never the whole catalogue in one scroll.
    /// macOS caches every symbol image it has drawn for the rest of the session and offers no
    /// way to purge it — scrolling all ~7,000 SF Symbols once cost ~500 MB. Showing a single
    /// category keeps a typical visit to a few dozen MB.
    private var symbolSections: [(title: String, items: [String])] {
        if !search.isEmpty {
            let results = catalog.searchSymbols(search)
            return results.isEmpty ? [] : [("Results", results)]
        }
        if category == Self.suggestedTitle {
            return [(category, IconPickerView.suggestedSymbols.filter(catalog.containsSymbol))]
        }
        return catalog.symbolSections
            .filter { $0.title == category }
            .map { ($0.title, $0.items) }
    }

    private var emojiSections: [(title: String, items: [IconCatalog.Emoji])] {
        if !search.isEmpty {
            let results = catalog.searchEmoji(search)
            return results.isEmpty ? [] : [("Results", results)]
        }
        return catalog.emojiSections.map { ($0.title, $0.items) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Mode segmented picker
            Picker("Mode", selection: $mode) {
                ForEach(PickerMode.allCases, id: \.self) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.top, 12)
            // The search is kept: many subjects (pants, dresses, brooms) exist only as emoji, so
            // switching tabs is how a fruitless symbol search continues.

            // Search bar
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
                TextField(mode == .symbols ? "Search symbols (e.g. money, heart, car)…" : "Search emoji (e.g. dog, pizza)…",
                          text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12)
            .padding(.top, 8)

            if mode == .symbols && search.isEmpty {
                categoryBar
            }

            Divider()
                .padding(.top, 8)

            switch mode {
            case .symbols:
                let sections = symbolSections
                if sections.isEmpty {
                    noResults("No symbols found")
                } else {
                    symbolsGrid(sections)
                        .id(category)   // start each category at the top
                }
            case .emoji:
                emojiGrid(emojiSections)
            }
        }
        .frame(width: 420, height: 500)
    }

    /// Horizontally scrolling category chips, like the tag filter bar.
    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(categoryTitles, id: \.self) { title in
                    let isSelected = category == title
                    Button {
                        category = title
                    } label: {
                        Text(title)
                            .font(.caption)
                            .fontWeight(isSelected ? .semibold : .regular)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.12),
                                        in: Capsule())
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(.top, 8)
    }

    private func noResults(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Symbol grid

    /// One LazyVGrid with pinned section headers, so only visible cells are ever built.
    private func symbolsGrid(_ sections: [(title: String, items: [String])]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 6, pinnedViews: [.sectionHeaders]) {
                ForEach(sections, id: \.title) { section in
                    Section {
                        ForEach(GridCell.cells(section.items, in: section.title)) { cell in
                            symbolCell(cell.value)
                        }
                    } header: {
                        sectionHeader(section.title)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    private func symbolCell(_ symbol: String) -> some View {
        let isSelected = FolderIcon.symbolName(selectedIcon) == symbol
        let isExtra = catalog.extraSymbols.contains(symbol)
        return Button {
            selectedIcon = FolderIcon.stored(symbol, isExtra: isExtra)
            search = ""
            onSelect()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                Image(FolderIcon.assetName(symbol, isExtra: isExtra))
                    .font(.system(size: 18))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .help(symbol)
    }

    // MARK: - Emoji grid

    private func emojiGrid(_ sections: [(title: String, items: [IconCatalog.Emoji])]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                customEmojiInput
                    .padding(.top, 12)

                if sections.isEmpty {
                    noResults("No emoji found")
                        .padding(.top, 40)
                } else {
                    LazyVGrid(columns: columns, spacing: 6, pinnedViews: [.sectionHeaders]) {
                        ForEach(sections, id: \.title) { section in
                            Section {
                                ForEach(GridCell.cells(section.items, in: section.title)) { cell in
                                    emojiCell(cell.value)
                                }
                            } header: {
                                sectionHeader(section.title)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    /// Custom emoji input — tap the field, then use ⌃⌘Space or paste any emoji.
    private var customEmojiInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Custom")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)
            HStack(spacing: 8) {
                TextField("Type or paste any emoji…", text: $customEmoji)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: customEmoji) {
                        let trimmed = customEmoji.trimmingCharacters(in: .whitespaces)
                        guard !trimmed.isEmpty && !isSFSymbolName(trimmed) else { return }
                        // Swift's Character type handles multi-scalar grapheme clusters,
                        // so prefix(1) correctly captures any single emoji including ZWJ sequences.
                        let first = String(trimmed.prefix(1))
                        if customEmoji != first { customEmoji = first }
                    }
                Button("Use") {
                    let trimmed = customEmoji.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty {
                        selectedIcon = trimmed
                        onSelect()
                    }
                }
                .disabled(customEmoji.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("Tip: place cursor in the field and press ⌃⌘Space for the system emoji picker.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func emojiCell(_ item: IconCatalog.Emoji) -> some View {
        let isSelected = selectedIcon == item.emoji
        return Button {
            selectedIcon = item.emoji
            search = ""
            onSelect()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                Text(item.emoji)
                    .font(.system(size: 20))
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .help(item.name)
    }

    // MARK: - Shared section header

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .fontWeight(.medium)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
            .padding(.vertical, 6)
            .background(.bar)
    }
}

import SwiftUI
import SwiftData

/// Tag dropdown: shows selected tags as dismissable colored pills, and a list of every tag as soon
/// as the field is clicked (or the chevron is), so existing tags are always visible — not hidden
/// until the user remembers what to type. Typing filters the list; if no tag has exactly that
/// name, a "Create '#name'" option is shown first.
struct TagPickerField: View {
    @Binding var selectedTags: [Tag]

    @Query(sort: \Tag.name) private var allTags: [Tag]
    @Environment(\.modelContext) private var modelContext

    @State private var searchText = ""
    @State private var isListOpen = false
    @State private var listContentHeight: CGFloat = 0
    @FocusState private var isFieldFocused: Bool

    /// The list grows with its rows up to this height, then scrolls.
    private let maxListHeight: CGFloat = 220

    private var trimmed: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matchingTags: [Tag] {
        Self.matching(allTags, search: trimmed)
    }

    /// Every tag when `search` is empty, else those whose name contains it; `tags`' order is kept.
    static func matching(_ tags: [Tag], search: String) -> [Tag] {
        guard !search.isEmpty else { return tags }
        return tags.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private var exactMatchExists: Bool {
        allTags.contains { $0.name.lowercased() == trimmed.lowercased() }
    }

    private var selectedIDs: Set<UUID> { Set(selectedTags.map(\.id)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Selected pills
            if !selectedTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(selectedTags) { tag in
                            selectedPill(tag)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }

            field

            if isListOpen {
                dropdown
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .zIndex(10)
            }
        }
        .zIndex(isListOpen ? 1 : 0)
        .animation(.easeInOut(duration: 0.12), value: isListOpen)
        .onChange(of: isFieldFocused) { _, focused in isListOpen = focused }
        .onChange(of: searchText) { _, text in if !text.isEmpty { isListOpen = true } }
    }

    // MARK: - Field

    private var field: some View {
        HStack(spacing: 6) {
            Image(systemName: "tag")
                .foregroundStyle(.tertiary)
                .font(.caption)
            TextField(selectedTags.isEmpty ? "Add a tag…" : "Add another…", text: $searchText)
                .textFieldStyle(.plain)
                .focused($isFieldFocused)
                .onSubmit { handleSubmit() }
                .onKeyPress(.escape) {
                    guard isListOpen else { return .ignored }   // let Escape close the sheet as usual
                    isListOpen = false
                    return .handled
                }
            Button {
                if isListOpen { isListOpen = false } else { isListOpen = true; isFieldFocused = true }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isListOpen ? 180 : 0))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isListOpen ? "Hide tags" : "Show all tags")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
        .focusRing(when: isFieldFocused, cornerRadius: 7)
    }

    // MARK: - Dropdown

    private var dropdown: some View {
        let tags = matchingTags
        let showCreate = !trimmed.isEmpty && !exactMatchExists
        return ScrollView {
            VStack(spacing: 0) {
                if showCreate {
                    createRow
                    if !tags.isEmpty { Divider().padding(.horizontal, 8) }
                }
                ForEach(tags) { tag in
                    tagRow(tag, isSelected: selectedIDs.contains(tag.id))
                }
                if tags.isEmpty && !showCreate {
                    Text(allTags.isEmpty ? "No tags yet — type a name to create one" : "No matching tags")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listContentHeight = $0 }
        }
        // Sized to its rows (a ScrollView alone takes all the height it's offered).
        .frame(height: min(max(listContentHeight, 1), maxListHeight))
        .scrollBounceBehavior(.basedOnSize)
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.separator, lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.10), radius: 8, y: 3)
    }

    // MARK: - Selected pill

    private func selectedPill(_ tag: Tag) -> some View {
        HStack(spacing: 3) {
            Text("#\(tag.name)")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(.white)
            Button {
                selectedTags.removeAll { $0.id == tag.id }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(hex: tag.color), in: Capsule())
    }

    // MARK: - Rows

    private var createRow: some View {
        Button { createAndSelect() } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .font(.system(size: 11))
                HStack(spacing: 0) {
                    Text("Create ")
                        .foregroundStyle(.secondary)
                    Text("#\(trimmed)")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                }
                .font(.callout)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Selected tags stay in the list with a checkmark; clicking toggles.
    private func tagRow(_ tag: Tag, isSelected: Bool) -> some View {
        Button { toggle(tag) } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: tag.color))
                    .frame(width: 8, height: 8)
                Text("#\(tag.name)")
                    .font(.callout)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(.primary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private func handleSubmit() {
        if exactMatchExists {
            if let tag = allTags.first(where: { $0.name.lowercased() == trimmed.lowercased() }),
               !selectedIDs.contains(tag.id) {
                toggle(tag)
            }
        } else if !trimmed.isEmpty {
            createAndSelect()
        }
    }

    private func toggle(_ tag: Tag) {
        if selectedIDs.contains(tag.id) {
            selectedTags.removeAll { $0.id == tag.id }
        } else {
            selectedTags.append(tag)
        }
        searchText = ""
    }

    private func createAndSelect() {
        let name = trimmed
        guard !name.isEmpty else { return }
        let tag = Tag(name: name, color: Tag.randomColor())
        modelContext.insert(tag)
        selectedTags.append(tag)
        searchText = ""
    }
}

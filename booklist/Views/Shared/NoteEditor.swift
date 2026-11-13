import SwiftUI

/// Multi-line formatted note input (see `RichNote`) with a small format bar. A TextEditor rather
/// than `TextField(axis: .vertical)`: on macOS, Return in a TextField commits the edit (and
/// selects all the text) instead of inserting a newline. TextEditor has no placeholder of its
/// own, so one is overlaid while empty.
struct NoteEditor: View {
    @Binding var text: AttributedString
    let placeholder: String

    @State private var selection = AttributedTextSelection()
    @State private var showingLink = false
    @State private var linkText = ""
    @State private var showingTextColors = false
    @State private var showingHighlights = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            formatBar
            TextEditor(text: $text, selection: $selection)
                .font(.body)
                .scrollContentBackground(.hidden)
                .attributedTextFormattingDefinition(NoteFormattingDefinition())
                .overlay(alignment: .topLeading) {
                    if text.characters.isEmpty {
                        Text(placeholder)
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 5)   // matches TextEditor's built-in text inset
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    // MARK: - Format bar

    private var typing: AttributeContainer { selection.typingAttributes(in: text) }

    private var formatBar: some View {
        HStack(spacing: 2) {
            let style = RichNote.style(of: typing.font)
            formatButton("bold", help: "Bold (⌘B)", isOn: style.bold, key: "b") {
                text.transformAttributes(in: &selection) {
                    $0.font = ($0.font ?? .body).bold(!style.bold)
                }
            }
            formatButton("italic", help: "Italic (⌘I)", isOn: style.italic, key: "i") {
                text.transformAttributes(in: &selection) {
                    $0.font = ($0.font ?? .body).italic(!style.italic)
                }
            }
            let underlined = typing.underlineStyle != nil
            formatButton("underline", help: "Underline (⌘U)", isOn: underlined, key: "u") {
                text.transformAttributes(in: &selection) { $0.underlineStyle = underlined ? nil : .single }
            }
            let struck = typing.strikethroughStyle != nil
            formatButton("strikethrough", help: "Strikethrough (⇧⌘X)", isOn: struck,
                         key: "x", modifiers: [.command, .shift]) {
                text.transformAttributes(in: &selection) { $0.strikethroughStyle = struck ? nil : .single }
            }
            Divider().frame(height: 14).padding(.horizontal, 4)
            formatButton("paintbrush.pointed", help: "Text Colour", isOn: typing.foregroundColor != nil) {
                showingTextColors = true
            }
            .popover(isPresented: $showingTextColors, arrowEdge: .bottom) {
                swatches(RichNote.textColors, current: typing.foregroundColor, removeLabel: "Default Colour") { color in
                    text.transformAttributes(in: &selection) { $0.foregroundColor = color }
                    showingTextColors = false
                }
            }
            formatButton("highlighter", help: "Highlight", isOn: typing.backgroundColor != nil) {
                showingHighlights = true
            }
            .popover(isPresented: $showingHighlights, arrowEdge: .bottom) {
                swatches(RichNote.highlights, current: typing.backgroundColor, removeLabel: "No Highlight") { color in
                    text.transformAttributes(in: &selection) { $0.backgroundColor = color }
                    showingHighlights = false
                }
            }
            Divider().frame(height: 14).padding(.horizontal, 4)
            formatButton("link", help: "Link (⌘K)", isOn: typing.link != nil, key: "k") {
                linkText = typing.link?.absoluteString ?? ""
                showingLink = true
            }
            .popover(isPresented: $showingLink, arrowEdge: .bottom) { linkPopover }
            formatButton("list.bullet", help: "Bulleted list", isOn: false) { toggleBullets() }
        }
    }

    private func formatButton(_ icon: String, help: String, isOn: Bool,
                              key: KeyEquivalent? = nil, modifiers: EventModifiers = .command,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 20)
                .background(isOn ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                            in: RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isOn ? .primary : .secondary)
        .help(help)
        .modifier(OptionalShortcut(key: key, modifiers: modifiers))
    }

    private struct OptionalShortcut: ViewModifier {
        let key: KeyEquivalent?
        let modifiers: EventModifiers
        func body(content: Content) -> some View {
            if let key { content.keyboardShortcut(key, modifiers: modifiers) } else { content }
        }
    }

    // MARK: - Colours

    /// A row of palette swatches plus a "remove" button; `apply(nil)` removes the colour.
    private func swatches(_ palette: [(name: String, color: Color)], current: Color?,
                          removeLabel: String, apply: @escaping (Color?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(palette, id: \.name) { entry in
                    Button { apply(entry.color) } label: {
                        Circle()
                            .fill(entry.color)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.primary.opacity(current == entry.color ? 0.8 : 0.15),
                                                           lineWidth: current == entry.color ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .help(entry.name)
                }
            }
            Button(removeLabel) { apply(nil) }
                .buttonStyle(.link)
                .font(.callout)
        }
        .padding(12)
    }

    // MARK: - Links

    private var linkPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("https://…", text: $linkText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .onSubmit(applyLink)
            HStack {
                if typing.link != nil {
                    Button("Remove Link", role: .destructive) { linkText = ""; applyLink() }
                }
                Spacer()
                Button("Cancel") { showingLink = false }
                Button("Apply", action: applyLink).keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
    }

    /// Links the selected text, or — with nothing selected — inserts the address as a link.
    private func applyLink() {
        showingLink = false
        let address = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = address.isEmpty ? nil : URL(string: address.contains("://") ? address : "https://" + address)
        if case .insertionPoint = selection.indices(in: text) {
            guard let url else { return }
            var piece = AttributedString(address)
            piece.link = url
            text.replaceSelection(&selection, with: piece)
        } else {
            text.transformAttributes(in: &selection) { $0.link = url }
        }
    }

    // MARK: - Bullets

    /// Adds "• " to every line the selection touches, or removes it when they all have one.
    private func toggleBullets() {
        let chars = text.characters
        let ranges: [Range<AttributedString.Index>] = switch selection.indices(in: text) {
        case .insertionPoint(let index): [index..<index]
        case .ranges(let set): Array(set.ranges)
        }
        // Line starts as character offsets — indices don't survive the edits below.
        var starts: [Int] = []
        for range in ranges {
            var lineStart = chars[..<range.lowerBound].lastIndex(of: "\n").map(chars.index(after:)) ?? chars.startIndex
            while true {
                starts.append(chars.distance(from: chars.startIndex, to: lineStart))
                guard let newline = chars[lineStart..<range.upperBound].firstIndex(of: "\n") else { break }
                lineStart = chars.index(after: newline)
                if lineStart >= range.upperBound { break }
            }
        }
        let allBulleted = starts.allSatisfy { chars[chars.index(chars.startIndex, offsetBy: $0)...].starts(with: RichNote.bullet) }
        text.transform(updating: &selection) { text in
            for offset in Set(starts).sorted(by: >) {
                let start = text.characters.index(text.characters.startIndex, offsetBy: offset)
                if allBulleted {
                    text.removeSubrange(start..<text.characters.index(start, offsetBy: RichNote.bullet.count))
                } else if !text.characters[start...].starts(with: RichNote.bullet) {
                    text.insert(AttributedString(RichNote.bullet), at: start)
                }
            }
        }
    }
}

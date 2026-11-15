import SwiftUI

/// Formatted notes: bold, italic, underline, strikethrough, links, and text colours/highlights
/// from a fixed palette. Never font sizes or free colours — a note can't break a card's layout
/// or become unreadable (black text in dark mode, white on a light card). A font is only kept as "bold and/or italic";
/// its size always comes from where the note is shown (editor or card).
///
/// `Bookmark.note` keeps the plain text (search, export, list view); `Bookmark.noteFormatted`
/// holds the formatting and is only trusted while its text still equals `note`.
nonisolated enum RichNote {
    /// The attributes a note may carry. Encoding with this scope also drops anything else.
    struct Attributes: AttributeScope {
        let font: AttributeScopes.SwiftUIAttributes.FontAttribute
        let underlineStyle: AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute
        let strikethroughStyle: AttributeScopes.SwiftUIAttributes.StrikethroughStyleAttribute
        let link: AttributeScopes.FoundationAttributes.LinkAttribute
        let foregroundColor: AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute
        let backgroundColor: AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute
    }

    /// System colours, so they adapt to light and dark mode.
    static let textColors: [(name: String, color: Color)] = [
        ("Red", .red), ("Orange", .orange), ("Green", .green),
        ("Blue", .blue), ("Purple", .purple), ("Pink", .pink),
    ]
    /// Translucent so the text on top stays readable in both modes.
    static let highlights: [(name: String, color: Color)] = [
        ("Yellow", .yellow.opacity(0.35)), ("Green", .green.opacity(0.3)), ("Blue", .blue.opacity(0.25)),
        ("Pink", .pink.opacity(0.25)), ("Orange", .orange.opacity(0.3)),
    ]

    static let bullet = "• "

    /// The value for `Bookmark.noteFormatted` — nil when the note has no formatting to keep.
    static func data(for text: AttributedString) -> Data? {
        let clean = normalized(text, base: .body)
        guard clean.runs.contains(where: { $0.font != nil || $0.underlineStyle != nil
                                            || $0.strikethroughStyle != nil || $0.link != nil
                                            || $0.foregroundColor != nil || $0.backgroundColor != nil })
        else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys   // same note → same bytes, so unchanged notes aren't rewritten
        return try? encoder.encode(clean, configuration: Attributes.self)
    }

    /// The note to show or edit, with fonts built on `base`. Plain `note` when there's no
    /// formatting, or when the formatting no longer matches the text.
    static func text(note: String?, formatted: Data?, base: Font) -> AttributedString {
        let plain = note ?? ""
        guard let formatted, let decoded = decode(formatted),
              String(decoded.characters) == plain else { return AttributedString(plain) }
        return normalized(decoded, base: base)
    }

    /// Keeps only the allowed attributes; bold/italic fonts are rebuilt on `base`, plain runs get
    /// no font so they inherit the surrounding one.
    static func normalized(_ text: AttributedString, base: Font) -> AttributedString {
        var result = AttributedString()
        for run in text.runs {
            var piece = AttributedString(text[run.range])
            var attributes = AttributeContainer()
            let style = style(of: run.font)
            if style.bold || style.italic { attributes.font = base.bold(style.bold).italic(style.italic) }
            if run.underlineStyle != nil { attributes.underlineStyle = .single }
            if run.strikethroughStyle != nil { attributes.strikethroughStyle = .single }
            if let link = run.link { attributes.link = link }
            if let color = run.foregroundColor, textColors.contains(where: { $0.color == color }) {
                attributes.foregroundColor = color
            }
            if let color = run.backgroundColor, highlights.contains(where: { $0.color == color }) {
                attributes.backgroundColor = color
            }
            piece.setAttributes(attributes)
            result += piece
        }
        return result
    }

    static func style(of font: Font?) -> (bold: Bool, italic: Bool) {
        guard let font else { return (false, false) }
        let resolved = font.resolve(in: EnvironmentValues().fontResolutionContext)
        return (resolved.isBold, resolved.isItalic)
    }

    // Cards are rebuilt often (hover, scrolling); decoding the same note each time is wasted work.
    private final class Box { let text: AttributedString; init(_ text: AttributedString) { self.text = text } }
    nonisolated(unsafe) private static let cache = NSCache<NSData, Box>()

    private static func decode(_ data: Data) -> AttributedString? {
        if let hit = cache.object(forKey: data as NSData) { return hit.text }
        guard let text = try? JSONDecoder().decode(AttributedString.self, from: data, configuration: Attributes.self)
        else { return nil }
        cache.setObject(Box(text), forKey: data as NSData)
        return text
    }
}

/// What the note editor allows: bold/italic (any size or family is reset to the editor's font),
/// single underline and strikethrough, links, and the palette colours (others are removed).
nonisolated struct NoteFormattingDefinition: AttributedTextFormattingDefinition {
    var body: some AttributedTextFormattingDefinition<RichNote.Attributes> {
        NoteFontConstraint()
        ValueConstraint(for: \.underlineStyle, values: [nil, .single], default: .single)
        ValueConstraint(for: \.strikethroughStyle, values: [nil, .single], default: .single)
        ValueConstraint(for: \.foregroundColor, values: Set([nil] + RichNote.textColors.map(\.color)), default: nil)
        ValueConstraint(for: \.backgroundColor, values: Set([nil] + RichNote.highlights.map(\.color)), default: nil)
    }
}

nonisolated private struct NoteFontConstraint: AttributedTextValueConstraint {
    typealias Scope = RichNote.Attributes
    typealias AttributeKey = AttributeScopes.SwiftUIAttributes.FontAttribute

    func constrain(_ container: inout Attributes) {
        let style = RichNote.style(of: container.font)
        container.font = style.bold || style.italic ? Font.body.bold(style.bold).italic(style.italic) : nil
    }
}

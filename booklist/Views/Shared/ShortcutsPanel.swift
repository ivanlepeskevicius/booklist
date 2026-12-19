import SwiftUI
import KeyboardShortcuts

/// Every fixed shortcut in the app, defined once. Menu items and buttons use these constants and
/// the Keyboard Shortcuts panel lists them, so the panel can't drift from what the keys do.
enum AppShortcuts {
    static let search          = KeyboardShortcut("f", modifiers: .command)
    static let selectAll       = KeyboardShortcut("a", modifiers: .command)
    static let openSelected    = KeyboardShortcut("o", modifiers: .command)
    static let deleteSelected  = KeyboardShortcut(.delete, modifiers: .command)
    static let toggleRead      = KeyboardShortcut("u", modifiers: [.command, .shift])
    static let archive         = KeyboardShortcut("e", modifiers: .command)
    static let importBookmarks = KeyboardShortcut("i", modifiers: [.command, .shift])
    static let tidyUp          = KeyboardShortcut("t", modifiers: [.command, .shift])
    static let masonry         = KeyboardShortcut("1", modifiers: .command)
    static let list            = KeyboardShortcut("2", modifiers: .command)
    // "=" rather than "+": on most layouts "+" needs Shift, so ⌘+ wouldn't fire reliably.
    static let largerCards     = KeyboardShortcut("=", modifiers: .command)
    static let smallerCards    = KeyboardShortcut("-", modifiers: .command)
    static let saveCapture     = KeyboardShortcut(.return, modifiers: .command)
    // A letter, not ⌘/: "/" needs Shift on Spanish and most European keyboards.
    static let showShortcuts   = KeyboardShortcut("k", modifiers: [.command, .shift])

    /// Scene id of the floating Keyboard Shortcuts panel.
    static let panelID = "keyboard-shortcuts"

    struct Entry: Identifiable, Equatable {
        let action: String
        let keys: String
        var id: String { action }
    }

    struct Section: Identifiable {
        let title: String
        let entries: [Entry]
        var id: String { title }
    }

    /// The panel's content. `globalCapture` and `captureKey` are the user's own choices
    /// (Settings), so they're passed in rather than fixed here.
    static func sections(globalCapture: String?, captureKey: String) -> [Section] {
        var capture: [Entry] = [
            Entry(action: "Save a link from any app", keys: globalCapture ?? "Not set — see Settings"),
        ]
        if captureKey != "none", let key = captureKey.first {
            capture.append(Entry(action: "Save a link", keys: display(KeyboardShortcut(KeyEquivalent(key), modifiers: .command))))
        }
        capture.append(Entry(action: "Save (in the Save Link window)", keys: display(saveCapture)))

        return [
            Section(title: "Capture", entries: capture),
            Section(title: "Find & move around", entries: [
                Entry(action: "Search", keys: display(search)),
                Entry(action: "Move the selection", keys: "← ↑ → ↓"),
                Entry(action: "Add the next item to the selection", keys: "⇧ + arrow"),
                Entry(action: "Select all", keys: display(selectAll)),
                Entry(action: "Close reader / clear selection", keys: "esc"),
            ]),
            Section(title: "Selected items", entries: [
                Entry(action: "Reader / preview", keys: "Space"),
                Entry(action: "Open in browser", keys: "↩  or  \(display(openSelected))"),
                Entry(action: "Mark as read / unread", keys: display(toggleRead)),
                Entry(action: "Archive / bring back", keys: display(archive)),
                Entry(action: "Move to Trash (asks first)", keys: display(deleteSelected)),
                Entry(action: "Undo", keys: "⌘Z"),
            ]),
            Section(title: "View", entries: [
                Entry(action: "Masonry", keys: display(masonry)),
                Entry(action: "List", keys: display(list)),
                Entry(action: "Larger cards", keys: display(largerCards)),
                Entry(action: "Smaller cards", keys: display(smallerCards)),
                Entry(action: "Import bookmarks", keys: display(importBookmarks)),
                Entry(action: "Tidy up (duplicates, broken links)", keys: display(tidyUp)),
                Entry(action: "Show / hide this panel", keys: display(showShortcuts)),
            ]),
            Section(title: "Writing notes", entries: [
                Entry(action: "Bold", keys: "⌘B"),
                Entry(action: "Italic", keys: "⌘I"),
                Entry(action: "Underline", keys: "⌘U"),
                Entry(action: "Strikethrough", keys: "⇧⌘X"),
                Entry(action: "Link", keys: "⌘K"),
            ]),
        ]
    }

    /// Mac-style text for a shortcut: modifiers in the system's order (⌃⌥⇧⌘), then the key.
    static func display(_ shortcut: KeyboardShortcut) -> String {
        let modifiers = shortcut.modifiers
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option)  { text += "⌥" }
        if modifiers.contains(.shift)   { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch shortcut.key {
        case .delete: text += "⌫"
        case .return: text += "↩"
        case .escape: text += "esc"
        case .space:  text += "Space"
        case "-":     text += "−"
        default:      text += String(shortcut.key.character).uppercased()
        }
        return text
    }
}

/// Help › Keyboard Shortcuts (⇧⌘K): opens the panel, or closes it when it's already showing.
/// (`WindowVisibilityToggle` stayed disabled — it didn't find the panel's scene.)
struct ShortcutsPanelToggle: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Button("Keyboard Shortcuts") {
            let isShowing = NSApp.windows.contains {
                $0.identifier?.rawValue.hasPrefix(AppShortcuts.panelID) == true && $0.isVisible
            }
            if isShowing {
                dismissWindow(id: AppShortcuts.panelID)
            } else {
                openWindow(id: AppShortcuts.panelID)
            }
        }
        .keyboardShortcut(AppShortcuts.showShortcuts)
    }
}

/// The floating Keyboard Shortcuts panel (Help › Keyboard Shortcuts, ⇧⌘K).
struct ShortcutsPanel: View {
    @AppStorage("captureShortcutKey") private var captureShortcutKey = "t"

    var body: some View {
        let sections = AppShortcuts.sections(
            globalCapture: KeyboardShortcuts.getShortcut(for: .captureFromAnywhere)?.description,
            captureKey: captureShortcutKey
        )
        // Two columns keep the panel short enough to sit beside the main window.
        let half = (sections.count + 1) / 2
        HStack(alignment: .top, spacing: 28) {
            column(Array(sections.prefix(half)))
            column(Array(sections.dropFirst(half)))
        }
        .padding(20)
        .fixedSize()
    }

    private func column(_ sections: [AppShortcuts.Section]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 5) {
                    Text(section.title)
                        .font(.headline)
                    // Keys pinned to the column's right edge, so they line up across sections.
                    ForEach(section.entries) { entry in
                        HStack(spacing: 12) {
                            Text(entry.action)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(entry.keys)
                                .fontWeight(.medium)
                        }
                    }
                }
            }
        }
        .frame(width: 300, alignment: .leading)
    }
}

#Preview {
    ShortcutsPanel()
}

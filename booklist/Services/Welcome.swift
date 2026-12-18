import Foundation
import SwiftData

/// The first-launch welcome (1.4.4): a short "how it works" sheet plus a few starter items to
/// play with. Only for brand-new users — anyone with a library, or who ran the app before,
/// never sees it unasked (Help › Welcome to booklist shows it again).
enum Welcome {
    /// Set while the welcome sheet should be showing; the main window presents it.
    nonisolated static let pendingKey = "welcomePending"
    nonisolated static let shownKey = "welcomeShown"
    /// UI tests: `-firstLaunch` behaves like a fresh install (starter items + welcome).
    nonisolated static let firstLaunchArgument = "-firstLaunch"

    /// `ranBefore`: this Mac ran booklist before — the welcome was shown, or any earlier version
    /// asked about the backup folder (every launch since 1.2 does, unless sync is on).
    nonisolated static func isFirstLaunch(libraryIsEmpty: Bool, ranBefore: Bool, syncEnabled: Bool) -> Bool {
        libraryIsEmpty && !ranBefore && !syncEnabled
    }

    /// Returns true when it's a first launch: the starter items were added and the sheet is pending.
    @discardableResult
    static func runIfNeeded(context: ModelContext, defaults: UserDefaults = .standard) -> Bool {
        // Never carried over from a previous run (e.g. quit with the sheet open, or a UI test that
        // stopped half-way — UI tests share this Mac's real defaults).
        defaults.set(false, forKey: pendingKey)
        let forced = LaunchMode.isUITesting && ProcessInfo.processInfo.arguments.contains(firstLaunchArgument)
        if forced {
            insertStarterItems(into: context)
            defaults.set(true, forKey: pendingKey)
            return true
        }
        guard !LaunchMode.isUITesting, !LaunchMode.isHostingTests else { return false }
        let isEmpty = ((try? context.fetchCount(FetchDescriptor<Bookmark>())) ?? 0) == 0
        let ranBefore = defaults.bool(forKey: shownKey) || defaults.string(forKey: "backupFolderPromptVersion") != nil
        guard isFirstLaunch(libraryIsEmpty: isEmpty, ranBefore: ranBefore, syncEnabled: SyncService.isEnabled) else {
            defaults.set(true, forKey: shownKey)
            return false
        }
        insertStarterItems(into: context)
        // A new library has nothing from before read/unread existed — keep the starters unread.
        defaults.set(true, forKey: ReadStateCleanSlate.doneKey)
        defaults.set(true, forKey: shownKey)
        defaults.set(true, forKey: pendingKey)
        return true
    }

    /// Three links in the Inbox whose notes explain the basics, and an empty folder to file them
    /// into — so the first thing a new user does ends in the Inbox-zero confetti.
    static func insertStarterItems(into context: ModelContext) {
        context.insert(Folder(name: "Reading", icon: "book.fill", color: "#F39C12", sortOrder: 0))
        let starters: [(title: String, path: String, description: String, note: String)] = [
            ("Getting Things Done — Wikipedia", "Getting_Things_Done",
             "A personal productivity method built around capturing everything and deciding later.",
             "This is a sample. When you're ready, drag these into the Reading folder — or delete them. An empty Inbox gets a little surprise 🎉"),
            ("Timeboxing — Wikipedia", "Timeboxing",
             "Giving a task a fixed amount of time instead of waiting until it's done.",
             "Select a card and press Space to read it right here, or ↩ to open it in your browser."),
            ("Pomodoro Technique — Wikipedia", "Pomodoro_Technique",
             "Working in short focused intervals separated by breaks.",
             "Everything you save lands here in the Inbox first, so you never have to decide where a link goes while saving it."),
        ]
        // Inserted oldest first, so the "start here" note shows up top in the newest-first Inbox.
        for (offset, starter) in starters.reversed().enumerated() {
            let bookmark = Bookmark(
                title: starter.title,
                url: "https://en.wikipedia.org/wiki/\(starter.path)",
                pageDescription: starter.description,
                note: starter.note,
                faviconURL: "https://en.wikipedia.org/static/favicon/wikipedia.ico"
            )
            bookmark.dateAdded = Date().addingTimeInterval(Double(offset - starters.count))
            context.insert(bookmark)
        }
    }
}

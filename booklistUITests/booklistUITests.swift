import AppKit
import XCTest

/// Launches the freshly built booklist.app from the build products folder with `-uiTesting`.
func launchBooklist(extraArguments: [String] = [], windowTimeout: TimeInterval = 10) -> XCUIApplication {
    var directory = Bundle(for: FolderDragUITests.self).bundleURL
    var appURL: URL?
    for _ in 0..<6 {
        directory.deleteLastPathComponent()
        let candidate = directory.appendingPathComponent("booklist.app")
        if FileManager.default.fileExists(atPath: candidate.path) {
            appURL = candidate
            break
        }
    }
    let app = appURL.map { XCUIApplication(url: $0) } ?? XCUIApplication(bundleIdentifier: "lepi.booklist")
    // Ignore restored window state: if the window was closed at the last quit, macOS would
    // otherwise relaunch with no window at all.
    // -showInDock YES (argument domain, this launch only): run as a regular app so the
    // window is shown — in menu-bar-only mode it can stay hidden under the test runner.
    app.launchArguments = ["-uiTesting", "-ApplePersistenceIgnoreState", "YES", "-showInDock", "YES"] + extraArguments
    app.launch()
    app.activate()
    if !app.windows.firstMatch.waitForExistence(timeout: 5) {
        // Fallback: open it from the menu bar icon, like a user would.
        app.statusItems.firstMatch.click()
        app.menuItems["Open booklist"].click()
    }
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: windowTimeout), "No booklist window\n\(app.debugDescription)")
    return app
}

/// A sidebar row's name as the user sees it. Folders show their item count, and rows with
/// subfolders expose name and count as one label ("Design, 1"); separate count texts ("2") are
/// returned as-is so callers can skip them with `isSidebarCount`.
func sidebarName(_ element: some XCUIElementAttributes) -> String {
    let text = element.label.isEmpty ? (element.value as? String ?? "") : element.label
    if let range = text.range(of: #", \d+$"#, options: .regularExpression) {
        return String(text[..<range.lowerBound])
    }
    return text
}

/// A folder's item count shown as its own text.
func isSidebarCount(_ name: String) -> Bool { !name.isEmpty && name.allSatisfy(\.isNumber) }

/// Drags folders in the sidebar several times in a row — the bug was "first move works,
/// later ones don't". Runs the real app with `-uiTesting` (in-memory sample data, sync off),
/// so the user's library and sync file are never touched.
///
/// These tests take over the mouse, so they only run when explicitly requested:
/// `touch /tmp/booklist-run-ui-tests` before running, delete it afterwards. Otherwise they
/// are skipped, keeping routine full-suite runs hands-off.
final class FolderDragUITests: XCTestCase {

    private static let sampleFolders: Set<String> = ["Design", "Music", "Reading", "UI Components", "Typography", "Jazz"]
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: "/tmp/booklist-run-ui-tests"),
                          "UI tests drive the mouse; touch /tmp/booklist-run-ui-tests to run them.")
        continueAfterFailure = false
        app = launchBooklist()
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    @MainActor
    func testRepeatedFolderMoves() throws {
        let sidebar = app.outlines.firstMatch
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10), app.debugDescription)
        waitForRootOrder(["Design", "Music", "Reading"])

        // 1. Reorder: Reading above Design.
        drag("Reading", to: "Design", zone: .above)
        waitForRootOrder(["Reading", "Design", "Music"])

        // 2. Reorder again: Design below Music.
        drag("Design", to: "Music", zone: .below)
        waitForRootOrder(["Reading", "Music", "Design"])

        // 3. Nest: Reading into Music (collapsed, so Reading disappears from view).
        drag("Reading", to: "Music", zone: .inside)
        waitForRootOrder(["Music", "Design"])

        // 4. Keep going after a nest: Design above Music.
        drag("Design", to: "Music", zone: .above)
        waitForRootOrder(["Design", "Music"])

        // 5–6. A few more, past the point where the old implementation gave up.
        drag("Music", to: "Design", zone: .above)
        waitForRootOrder(["Music", "Design"])
        drag("Music", to: "Design", zone: .below)
        waitForRootOrder(["Design", "Music"])
    }

    // MARK: - Helpers

    private enum Zone { case above, inside, below }

    /// Folder rows with subfolders expose their name as the label, leaf rows as the value.
    /// Found by position in the sidebar — predicate queries found the row but then failed to
    /// re-resolve it, while index-bound elements resolve reliably.
    private func folderText(_ name: String) -> XCUIElement? {
        let texts = app.outlines.firstMatch.staticTexts
        guard let index = texts.allElementsBoundByIndex.firstIndex(where: { displayedName($0) == name }) else { return nil }
        return texts.element(boundBy: index)
    }

    private func displayedName(_ element: XCUIElement) -> String { sidebarName(element) }

    /// Drops at the top edge, centre or bottom edge of the target row's label — the drop
    /// zones are the top quarter / middle / bottom quarter of the row.
    private func drag(_ source: String, to target: String, zone: Zone) {
        guard let from = folderText(source) else {
            return XCTFail("\(source) not found in sidebar: \(visibleFolderOrder())")
        }
        guard let to = folderText(target) else {
            return XCTFail("\(target) not found in sidebar: \(visibleFolderOrder())")
        }
        // Offsets stay inside the label: the app's zones are measured on the label itself.
        let dy: CGFloat = switch zone {
        case .above:  0.08
        case .inside: 0.5
        case .below:  0.92
        }
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .click(forDuration: 0.4,
                   thenDragTo: to.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy)))
    }

    /// Visible top-level-ish folder names in sidebar order (collapsed children aren't visible).
    /// Read from one snapshot: querying element by element fails if a row disappears mid-read
    /// (e.g. while the sidebar animates a move).
    private func visibleFolderOrder() -> [String] {
        guard let root = try? app.outlines.firstMatch.snapshot() else { return [] }
        var names: [String] = []
        func walk(_ node: XCUIElementSnapshot) {
            if node.elementType == .staticText {
                let name = sidebarName(node)
                if Self.sampleFolders.contains(name) { names.append(name) }
            }
            node.children.forEach(walk)
        }
        walk(root)
        return names
    }

    private func waitForRootOrder(_ expected: [String], file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline {
            if visibleFolderOrder() == expected { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTFail("Expected \(expected), got \(visibleFolderOrder())\n\(app.debugDescription)", file: file, line: line)
    }
}

/// Heavy-usage session on a large generated library (`-stressItems`): view switching,
/// scrolling, card sizes, search, select-all, bulk delete + undo, and opening capture —
/// repeated for several rounds. Checks the app stays alive and responsive throughout;
/// memory is sampled from outside the process while it runs.
///
/// Timings here are not user-facing timings: before every step XCUITest snapshots the whole
/// accessibility tree, which makes the List view's table create a row view for *every* row
/// (~80 s and +1.5 GB at 3,000 items, measured with `sample`). For real numbers, launch the
/// built app directly with `-uiTesting -stressItems N` and measure with `footprint`.
/// Opt-in like the other UI tests (`/tmp/booklist-run-ui-tests`).
final class StressUITests: XCTestCase {

    private var app: XCUIApplication!
    private var window: XCUIElement { app.windows.firstMatch }

    override func setUpWithError() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: "/tmp/booklist-run-ui-tests"),
                          "UI tests drive the mouse; touch /tmp/booklist-run-ui-tests to run them.")
        continueAfterFailure = false
        let items = ProcessInfo.processInfo.environment["STRESS_ITEMS"] ?? "3000"
        // -captureShortcutKey t: argument domain, this launch only — ⌘T opens capture whatever
        // the user's own setting is.
        app = launchBooklist(extraArguments: ["-stressItems", items, "-captureShortcutKey", "t"], windowTimeout: 60)
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    @MainActor
    func testHeavyUsage() throws {
        XCTAssertTrue(app.outlines.firstMatch.waitForExistence(timeout: 60))
        let rounds = Int(ProcessInfo.processInfo.environment["STRESS_ROUNDS"] ?? "6") ?? 6

        for round in 0..<rounds {
            XCTContext.runActivity(named: "Round \(round)") { _ in
                // Big lists: All in masonry, then list, scrolled hard both ways.
                selectSidebar("All")
                app.typeKey("1", modifierFlags: .command)
                scrollContent(times: 8)
                app.typeKey("2", modifierFlags: .command)
                scrollContent(times: 8)
                app.typeKey("1", modifierFlags: .command)

                // Card sizes up and down (each change re-lays out every card).
                for _ in 0..<3 { app.typeKey("=", modifierFlags: .command) }
                scrollContent(times: 3)
                for _ in 0..<3 { app.typeKey("-", modifierFlags: .command) }

                // Jump between sidebar sections and nested folders.
                for name in ["Inbox", "Wishlist", "Folder \(round)", "Folder \(round).A", "Folder \(round).A.1", "Folder \(round + 1).B", "All"] {
                    selectSidebar(name)
                    scrollContent(times: 1)
                }

                // Search while typing, then clear.
                app.typeKey("f", modifierFlags: .command)
                app.typeText("lorem ips")
                app.typeKey("a", modifierFlags: .command)
                app.typeText("headphones")
                app.typeKey("a", modifierFlags: .command)
                app.typeKey(.delete, modifierFlags: [])
                app.typeKey(.escape, modifierFlags: [])

                // Select everything in a folder, bulk delete, undo.
                selectSidebar("Folder \(round + 2)")
                if let card = firstCardTitle() {
                    card.click()
                    app.typeKey("a", modifierFlags: .command)
                    app.typeKey(.delete, modifierFlags: .command)
                    app.typeKey("z", modifierFlags: .command)
                    app.typeKey(.escape, modifierFlags: [])
                }

                // Open capture and dismiss it.
                app.typeKey("t", modifierFlags: .command)
                app.typeKey(.escape, modifierFlags: [])

                XCTAssertEqual(app.state, .runningForeground, "booklist stopped running in round \(round)")
                XCTAssertTrue(window.exists, "Main window disappeared in round \(round)")
            }
        }
    }

    // MARK: - Helpers

    private func selectSidebar(_ name: String) {
        let sidebar = app.outlines.firstMatch
        let texts = sidebar.staticTexts
        guard let index = texts.allElementsBoundByIndex.firstIndex(where: {
            sidebarName($0) == name
        }) else { return }   // collapsed subfolder — skip rather than fail
        texts.element(boundBy: index).click()
    }

    private func scrollContent(times: Int) {
        let point = window.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.55))
        for _ in 0..<times { point.scroll(byDeltaX: 0, deltaY: -1200) }
        for _ in 0..<times { point.scroll(byDeltaX: 0, deltaY: 1200) }
    }

    /// A card's title (stress items are titled "<number> …"). Clicking the title selects the
    /// card; the hover buttons (open link etc.) sit on the image, away from it.
    private func firstCardTitle() -> XCUIElement? {
        let title = window.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+ .*")).firstMatch
        return title.exists && title.isHittable ? title : nil
    }
}

/// Everyday flows, the way a user would do them: capture (page + shop link), the wishlist
/// toggle respecting the user's choice, delete + undo, search, Settings, keyboard + reader,
/// and a long masonry list loading more cards. Uses the in-memory sample library
/// (`-uiTesting`); capture and the reader load real web pages.
/// Opt-in like the other UI tests (`/tmp/booklist-run-ui-tests`).
final class UserFlowUITests: XCTestCase {

    private var app: XCUIApplication!
    private var window: XCUIElement { app.windows.firstMatch }

    override func setUpWithError() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: "/tmp/booklist-run-ui-tests"),
                          "UI tests drive the mouse; touch /tmp/booklist-run-ui-tests to run them.")
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    private func launch(_ extra: [String] = []) {
        app = launchBooklist(extraArguments: ["-captureShortcutKey", "t"] + extra, windowTimeout: 30)
        XCTAssertTrue(app.outlines.firstMatch.waitForExistence(timeout: 30))
    }

    // MARK: - Capture

    @MainActor
    func testCaptureAPage() throws {
        launch()
        let sheet = openCapture()
        paste("https://en.wikipedia.org/wiki/Avatar:_The_Last_Airbender", into: sheet.textFields["Paste a link…"])
        XCTAssertTrue(waitForText(in: sheet, containing: "Avatar", timeout: 25), "Title wasn't fetched\n\(sheet.debugDescription)")
        XCTAssertTrue(sheet.buttons["Save Bookmark"].isEnabled)
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "Capture didn't close after ⌘Return")
        XCTAssertTrue(waitForText(in: window, containing: "Avatar", timeout: 10), "Saved page isn't in the Inbox")
    }

    /// The whole form is there while the page loads, and what the user types wins over the fetch.
    @MainActor
    func testCaptureTitleTypedWhileLoading() throws {
        launch()
        let sheet = openCapture()
        paste("https://en.wikipedia.org/wiki/Avatar:_The_Last_Airbender", into: sheet.textFields["Paste a link…"])
        let titleField = sheet.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Loading' OR placeholderValue == 'Page title'")).firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: 2), "The title field waits for the page\n\(sheet.debugDescription)")
        titleField.click()
        app.typeKey("a", modifierFlags: .command)
        app.typeText("Bending show")
        // Loading is over when the title's placeholder stops saying so.
        XCTAssertTrue(waitUntil(timeout: 25) { titleField.placeholderValue == "Page title" }, "The page didn't finish loading")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(titleField.value as? String, "Bending show", "The fetch replaced the typed title")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        XCTAssertTrue(waitForText(in: window, containing: "Bending show", timeout: 10), "Saved with the wrong title")
    }

    @MainActor
    func testCaptureAShopLink() throws {
        launch()
        let sheet = openCapture()
        paste("https://www.amazon.es/gp/product/B0GT9F92N2?smid=A1PQIIO52BJNPL&psc=1", into: sheet.textFields["Paste a link…"])
        XCTAssertTrue(sheet.buttons["Save to Wishlist"].waitForExistence(timeout: 10), "Amazon link didn't default to wishlist\n\(sheet.debugDescription)")
        XCTAssertTrue(waitForText(in: sheet, containing: "Outsunny", timeout: 25), "Title wasn't fetched\n\(sheet.debugDescription)")
        let priceFilled = waitUntil(timeout: 10) {
            sheet.textFields.allElementsBoundByIndex.contains { ($0.value as? String)?.contains(where: \.isNumber) == true && ($0.value as? String)?.contains(".") == true }
        }
        XCTAssertTrue(priceFilled, "Price wasn't filled in\n\(sheet.debugDescription)")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10))
        selectSidebar("Wishlist")
        XCTAssertTrue(waitForText(in: window, containing: "Outsunny", timeout: 10), "Saved item isn't in the Wishlist")
    }

    @MainActor
    func testWishlistToggleRespectsUserChoice() throws {
        launch()
        let sheet = openCapture()
        paste("https://www.amazon.es/gp/product/B0GT9F92N2?smid=A1PQIIO52BJNPL&psc=1", into: sheet.textFields["Paste a link…"])
        XCTAssertTrue(sheet.buttons["Save to Wishlist"].waitForExistence(timeout: 10))
        // Turn it off right away — before the page has finished loading.
        sheet.switches.firstMatch.click()
        XCTAssertTrue(sheet.buttons["Save Bookmark"].waitForExistence(timeout: 5))
        // Let the fetch finish; product detection must not switch it back on.
        _ = waitForText(in: sheet, containing: "Outsunny", timeout: 25)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertTrue(sheet.buttons["Save Bookmark"].exists, "The fetch overrode the user's choice")
        XCTAssertFalse(sheet.buttons["Save to Wishlist"].exists)
        sheet.buttons["Cancel"].click()
    }

    // MARK: - Library

    @MainActor
    func testDeleteAndUndo() throws {
        launch()
        let title = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), window.debugDescription)
        title.click()
        // Deleting asks first; Cancel leaves the item alone.
        app.typeKey(.delete, modifierFlags: .command)
        let dialog = window.sheets.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "⌘⌫ didn't ask for confirmation\n\(window.debugDescription)")
        dialog.buttons["Cancel"].click()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 5))
        XCTAssertTrue(title.exists, "Cancel deleted the card")

        app.typeKey(.delete, modifierFlags: .command)
        XCTAssertTrue(dialog.waitForExistence(timeout: 5))
        dialog.buttons["Move to Trash"].click()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "Move to Trash didn't remove the card")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(title.waitForExistence(timeout: 5), "⌘Z didn't bring the card back")
    }

    @MainActor
    func testTrash() throws {
        launch()
        let title = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.rightClick()
        contextMenuItem("Delete").click()   // Edit › Delete has the same name
        let dialog = window.sheets.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "Delete didn't ask for confirmation")
        XCTAssertTrue(waitForText(in: dialog, containing: "after 30 days", timeout: 2) || hasText(in: dialog, containing: "Trash"),
                      dialog.debugDescription)
        dialog.buttons["Move to Trash"].click()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))

        selectSidebar("Trash")
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Deleted item isn't in the Trash\n\(window.debugDescription)")
        title.rightClick()
        XCTAssertTrue(contextMenuItem("Delete Immediately").exists, "No Delete Immediately in the Trash")
        contextMenuItem("Restore").click()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "Restored item stayed in the Trash")
        XCTAssertTrue(waitForText(in: window, containing: "Trash is empty", timeout: 5))

        selectSidebar("Inbox")
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Restored item isn't back in the Inbox")
    }

    /// The edit panel edits a draft and saves it after a pause and on Done — the note must still
    /// end up on the bookmark, and typing must not be lost when Done is pressed right away.
    @MainActor
    func testEditNoteIsSaved() throws {
        launch()
        let title = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.rightClick()
        app.menuItems["Edit"].click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Edit panel didn't open")
        let note = sheet.textViews.firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), sheet.debugDescription)
        note.click()
        app.typeKey("a", modifierFlags: .command)
        note.typeText("Saved from the draft")
        sheet.buttons["Done"].click()       // straight away — before the 0.6 s autosave
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(waitForText(in: window, containing: "Saved from the draft", timeout: 5),
                      "The edited note isn't on the card")
    }

    /// Existing tags must be visible without typing (ADHD: out of sight, out of mind), and picking
    /// one must keep the list open for the next.
    @MainActor
    func testTagDropdownShowsAllTags() throws {
        launch()
        let title = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.rightClick()
        app.menuItems["Edit"].click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Edit panel didn't open")

        let field = sheet.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Add'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), sheet.debugDescription)
        field.click()
        let music = sheet.buttons.matching(NSPredicate(format: "label CONTAINS '#music'")).firstMatch
        XCTAssertTrue(music.waitForExistence(timeout: 3), "Tags aren't listed before typing\n\(sheet.debugDescription)")
        music.click()

        // Picked: a pill appears, and the list is still open with the other tags.
        XCTAssertTrue(sheet.descendants(matching: .any).matching(NSPredicate(format: "label == '#music' OR value == '#music'")).count >= 2
                      || sheet.staticTexts["#music"].exists, "No #music pill after picking it")
        XCTAssertTrue(sheet.buttons.matching(NSPredicate(format: "label CONTAINS '#design'")).firstMatch.exists,
                      "The list closed after picking a tag")

        // Leave the sample data as other tests expect it.
        sheet.buttons.matching(NSPredicate(format: "label CONTAINS '#music'")).firstMatch.click()
        sheet.buttons["Done"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }

    /// Tester: the selection bar (and its Move menu) only appeared with 2+ items selected.
    @MainActor
    func testMoveSingleItemFromSelectionBar() throws {
        launch()   // opens on the Inbox, where "SwiftUI by Example" lives
        let title = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.click()
        XCTAssertTrue(window.staticTexts["1 selected"].waitForExistence(timeout: 3),
                      "No selection bar for a single item\n\(window.debugDescription)")
        let moveMenu = window.descendants(matching: .any).matching(NSPredicate(format: "label == 'Move to' OR title == 'Move to'")).firstMatch
        XCTAssertTrue(moveMenu.exists, "No Move menu in the selection bar")
        moveMenu.click()
        app.menuItems["Reading"].click()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "The item didn't leave the Inbox")

        // No confirmation, but a note says what happened — and Undo puts it back.
        XCTAssertTrue(waitForText(in: window, containing: "to Reading", timeout: 3),
                      "No note after moving\n\(window.debugDescription)")
        window.buttons["Undo"].click()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Undo didn't bring the item back to the Inbox")
    }

    /// Filing the last Inbox items shows the celebration message (the confetti itself is hidden
    /// from accessibility, so the message is what the test can see).
    @MainActor
    func testInboxZero() throws {
        launch()   // opens on the Inbox: two sample links
        let title = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.click()
        app.typeKey("a", modifierFlags: .command)
        XCTAssertTrue(window.staticTexts["2 selected"].waitForExistence(timeout: 3), window.debugDescription)
        window.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Move to' OR title == 'Move to'")).firstMatch.click()
        app.menuItems["Reading"].click()

        XCTAssertTrue(waitForText(in: window, containing: "All caught up 🎉", timeout: 5),
                      "No celebration after emptying the Inbox\n\(window.debugDescription)")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(title.waitForExistence(timeout: 5), "⌘Z didn't bring the items back")
    }

    /// A fresh install gets the welcome and the starter items; an ordinary launch gets neither.
    @MainActor
    func testFirstLaunchWelcome() throws {
        launch(["-firstLaunch"])
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "No welcome on a first launch\n\(window.debugDescription)")
        XCTAssertTrue(waitForText(in: sheet, containing: "Welcome to booklist", timeout: 3))
        XCTAssertTrue(waitForText(in: sheet, containing: "import", timeout: 3), "The welcome doesn't mention import")
        sheet.buttons["Get Started"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Get Started didn't close the welcome")
        XCTAssertTrue(window.staticTexts.matching(titlePredicate("Getting Things Done")).firstMatch.waitForExistence(timeout: 5),
                      "No starter items in the Inbox\n\(window.debugDescription)")
        XCTAssertFalse(window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch.exists,
                       "Developer sample data was added on top of the starter items")

        app.terminate()
        launch()
        XCTAssertTrue(window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(window.sheets.firstMatch.exists, "The welcome showed on an ordinary launch")
    }

    /// Tester: cards should say which folder they're in, so a parent folder's view shows what's
    /// already in a subfolder and a move is visible on the card at once.
    @MainActor
    func testCardShowsFolder() throws {
        launch()
        selectSidebar("All")
        let title = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        func cardShows(_ text: String) -> Bool {
            window.staticTexts.matching(NSPredicate(format: "label == %@ OR value == %@", text, text)).count > 0
        }
        XCTAssertTrue(cardShows("Inbox"), "An unfiled bookmark's card doesn't say Inbox\n\(window.debugDescription)")

        title.rightClick()
        app.menuItems["Move to Folder"].click()
        app.menuItems["Design › Typography"].click()
        XCTAssertTrue(waitUntil(timeout: 5) { cardShows("Design › Typography") },
                      "The card didn't show its new folder after the move\n\(window.debugDescription)")

        // Inside Design, Design itself is its icon: only the rest of the path is spelled out.
        selectSidebar("Design")
        XCTAssertTrue(title.waitForExistence(timeout: 5), "The moved item isn't in its parent folder's view")
        XCTAssertTrue(waitUntil(timeout: 5) { cardShows("› Typography") },
                      "Inside Design the card should show \"› Typography\"\n\(window.debugDescription)")
        XCTAssertFalse(cardShows("Design › Typography"), "The viewed folder's name is still repeated on the card")
    }

    /// Organize mode: dependable buttons to reorder, nest and un-nest folders (drag & drop is finicky).
    @MainActor
    func testOrganizeFolders() throws {
        launch()
        let sidebar = app.outlines.firstMatch
        let organize = window.buttons["Organize"]
        XCTAssertTrue(organize.waitForExistence(timeout: 5), "No Organize button\n\(window.debugDescription)")
        organize.click()
        func row(_ name: String) -> XCUIElement { sidebar.staticTexts[name].firstMatch }
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.6)) }   // moves animate
        XCTAssertTrue(row("Jazz").waitForExistence(timeout: 3), "Organize mode didn't list nested folders\n\(sidebar.debugDescription)")

        // Up: Music moves above Design.
        sidebar.buttons["Move Music up"].click()
        settle()
        XCTAssertLessThan(row("Music").frame.minY, row("Design").frame.minY, "Music didn't move up")

        // To the top level: Jazz is no longer indented under Music.
        let jazzIndent = row("Jazz").frame.minX
        sidebar.buttons["Move Jazz to the top level"].click()
        settle()
        // One indentation step is 14 pt (icons differ in width, so names don't line up exactly).
        XCTAssertLessThan(row("Jazz").frame.minX, jazzIndent - 8, "Jazz is still nested")

        // Nest: Reading goes inside Music, chosen from the menu.
        // AppKit exposes a menu button's name as its title.
        sidebar.menuButtons.matching(NSPredicate(format: "title == 'Nest Reading in…' OR label == 'Nest Reading in…'")).firstMatch.click()
        app.menuItems["Music"].click()
        settle()
        XCTAssertGreaterThan(row("Reading").frame.minX, row("Music").frame.minX + 8, "Reading wasn't nested")

        // Done: back to the normal sidebar, folders still there and selectable.
        window.buttons["Done"].click()
        settle()   // the sidebar list rebuilds when organize mode ends
        XCTAssertTrue(window.buttons["Organize"].waitForExistence(timeout: 3))
        XCTAssertFalse(sidebar.buttons["Move Music up"].exists, "Organize controls still showing")
        // Found by position, like FolderDragUITests: predicate queries on the rebuilt sidebar
        // don't re-resolve reliably. Normal rows put the name in label (with subfolders) or value.
        let texts = sidebar.staticTexts
        let names = texts.allElementsBoundByIndex.map { sidebarName($0) }.filter { !isSidebarCount($0) }
        XCTAssertTrue(names.contains("Reading") == false, "Reading should be inside (collapsed) Music: \(names)")
        let index = try XCTUnwrap(names.firstIndex(of: "Music"), "Folders missing after Done: \(names)")
        XCTAssertEqual(Array(names.drop { $0 != "Music" }.prefix(3)), ["Music", "Jazz", "Design"])
        texts.element(boundBy: index).click()   // selectable again
    }

    /// Wishlist items open a read-only preview (not the reader) with the title, price and note.
    @MainActor
    func testWishlistPreview() throws {
        launch()
        selectSidebar("All")
        let title = window.staticTexts.matching(titlePredicate("Sony WH-1000XM5")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.click()
        let tagLabel = NSPredicate(format: "label == '#want-to-buy' OR value == '#want-to-buy'")
        let tagsBefore = window.staticTexts.matching(tagLabel).count   // the tag bar's chip
        app.typeKey(.space, modifierFlags: [])        // like Quick Look

        // "Add a note…" only exists in the panel (the price is on the card too).
        let notePrompt = window.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Add a note' OR title CONTAINS 'Add a note' OR value CONTAINS 'Add a note'")).firstMatch
        XCTAssertTrue(notePrompt.waitForExistence(timeout: 5), "Preview panel didn't open\n\(window.debugDescription)")
        XCTAssertGreaterThanOrEqual(window.staticTexts.matching(NSPredicate(format: "value == '€349.00' OR label == '€349.00'")).count, 2,
                                    "Price not shown in the preview")
        XCTAssertTrue(window.webViews.count == 0, "A wishlist item opened the web reader instead of the preview")
        XCTAssertGreaterThan(window.staticTexts.matching(tagLabel).count, tagsBefore, "The item's tag isn't in the preview")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(notePrompt.waitForNonExistence(timeout: 5), "Escape didn't close the preview")
    }

    /// Tester bug: the folder selected before Organize was still selected after Done. Done now
    /// returns to Inbox.
    @MainActor
    func testOrganizeLeavesNoStaleSelection() throws {
        launch()
        let sidebar = app.outlines.firstMatch
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.6)) }
        func selectedRows() -> [String] {
            sidebar.outlineRows.allElementsBoundByIndex
                .filter(\.isSelected)
                .map { row in row.staticTexts.allElementsBoundByIndex.map { sidebarName($0) }.filter { !isSidebarCount($0) }.joined(separator: ",") }
        }

        // Open Design and select its subfolder Typography.
        let design = sidebar.outlineRows.containing(NSPredicate(format: "label == 'Design' OR value == 'Design' OR label BEGINSWITH 'Design, '")).firstMatch
        XCTAssertTrue(design.waitForExistence(timeout: 10))
        selectSidebar("Design")
        settle()
        design.disclosureTriangles.firstMatch.click()
        let typography = sidebar.staticTexts["Typography"].firstMatch
        XCTAssertTrue(typography.waitForExistence(timeout: 3), sidebar.debugDescription)
        typography.click()
        settle()

        window.buttons["Organize"].click()
        sidebar.buttons["Move Typography up"].click()
        settle()
        window.buttons["Done"].click()
        settle()

        XCTAssertEqual(selectedRows(), ["Inbox"], "Organize › Done didn't return to Inbox\n\(sidebar.debugDescription)")
        XCTAssertEqual(window.title, "Inbox", "The content area didn't follow the sidebar back to Inbox")
    }

    /// Many subjects exist only as emoji (dresses, pants, brooms): switching from Symbols to Emoji
    /// must keep the search instead of making the user retype it.
    @MainActor
    func testIconSearchSurvivesTabSwitch() throws {
        launch()
        window.buttons["New Folder"].click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "New Folder sheet didn't open")
        sheet.buttons["Choose icon"].click()
        let field = app.popovers.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Icon picker didn't open\n\(app.debugDescription)")
        field.click()
        field.typeText("dress")
        app.popovers.radioButtons["Emoji"].click()
        XCTAssertEqual(app.popovers.textFields.firstMatch.value as? String, "dress", "Switching to Emoji cleared the search")
        XCTAssertTrue(app.popovers.staticTexts["👗"].waitForExistence(timeout: 3)
                      || app.popovers.buttons["👗"].exists, "Emoji results for the kept search aren't shown\n\(app.popovers.firstMatch.debugDescription)")
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
    }

    /// The themed sections lead the picker, and an icon from another set (the violin) can be
    /// picked like a Tabler one. Screenshots of two sections are kept for a visual check.
    @MainActor
    func testIconPickerThemedSections() throws {
        launch()
        window.buttons["New Folder"].click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "New Folder sheet didn't open")
        sheet.buttons["Choose icon"].click()
        let popover = app.popovers.firstMatch
        XCTAssertTrue(popover.waitForExistence(timeout: 5), "Icon picker didn't open")

        for section in ["Clothes & Accessories", "Music"] {
            let chip = popover.buttons[section]
            XCTAssertTrue(chip.waitForExistence(timeout: 3), "No \(section) chip\n\(popover.debugDescription)")
            chip.click()
            let shot = XCTAttachment(screenshot: popover.screenshot())
            shot.name = section
            shot.lifetime = .keepAlways
            add(shot)
        }

        let violin = popover.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'violin' OR identifier CONTAINS[c] 'violin'")).firstMatch
        XCTAssertTrue(violin.waitForExistence(timeout: 3), "No violin in Music\n\(popover.debugDescription)")
        violin.click()
        XCTAssertTrue(sheet.staticTexts["violin"].waitForExistence(timeout: 3), "Picking the violin didn't select it\n\(sheet.debugDescription)")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// Favorites: a heart on a wishlist item puts it in the Favorites section and the tag bar's
    /// heart chip filters any view to favorites. Both lists are memoized, so they must refresh.
    @MainActor
    func testFavorites() throws {
        launch()
        selectSidebar("All")
        let sony = window.staticTexts.matching(titlePredicate("Sony WH-1000XM5")).firstMatch
        let other = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(sony.waitForExistence(timeout: 10))
        XCTAssertFalse(window.buttons["Favorites"].exists, "Heart chip shown with no favorites")

        sony.rightClick()
        app.menuItems["Add to Favorites"].click()

        // The tag bar's heart chip filters All down to the favorite.
        let chip = window.buttons["Favorites"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "No heart chip after adding a favorite\n\(window.debugDescription)")
        chip.click()
        XCTAssertTrue(other.waitForNonExistence(timeout: 5), "The chip didn't filter out non-favorites")
        XCTAssertTrue(sony.exists, "The favorite was filtered out")
        chip.click()
        XCTAssertTrue(other.waitForExistence(timeout: 5), "Turning the chip off didn't show everything again")

        // The Favorites section lists it regardless of folder.
        selectSidebar("Favorites")
        XCTAssertTrue(sony.waitForExistence(timeout: 5), "Favorite missing from Favorites\n\(window.debugDescription)")
        XCTAssertFalse(other.exists, "A non-favorite is in Favorites")

        sony.rightClick()
        app.menuItems["Remove from Favorites"].click()
        XCTAssertTrue(sony.waitForNonExistence(timeout: 5), "Removed favorite still in Favorites")
        XCTAssertTrue(waitForText(in: window, containing: "No favorites yet", timeout: 5))
    }

    /// Read state: links start unread (sample data skips the launch clean slate), the Unread chip
    /// filters, and Mark as Read / Unread from the context menu. Wishlist items never count.
    @MainActor
    func testReadState() throws {
        launch()
        selectSidebar("All")
        let link = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        let product = window.staticTexts.matching(titlePredicate("Sony WH-1000XM5")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        XCTAssertTrue(product.exists)

        let chip = window.buttons["Unread"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "No Unread chip with unread links\n\(window.debugDescription)")
        chip.click()
        XCTAssertTrue(product.waitForNonExistence(timeout: 5), "A wishlist item counted as unread")
        XCTAssertTrue(link.exists, "An unread link was filtered out")

        link.rightClick()
        app.menuItems["Mark as Read"].click()
        XCTAssertTrue(link.waitForNonExistence(timeout: 5), "A read link stayed in the Unread filter")

        chip.click()
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Turning the chip off didn't show everything again")
        link.rightClick()
        XCTAssertTrue(app.menuItems["Mark as Unread"].waitForExistence(timeout: 5), "Read link offers no Mark as Unread")
        app.menuItems["Mark as Unread"].click()
        chip.click()
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Marked unread, but not in the Unread filter")
        chip.click()
    }

    /// Archive takes an item out of the Inbox (and its searches) into Archive; Bring Back returns it.
    @MainActor
    func testArchive() throws {
        launch()   // opens on the Inbox
        let link = window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.rightClick()
        app.menuItems["Archive"].click()
        XCTAssertTrue(link.waitForNonExistence(timeout: 5), "Archived item stayed in the Inbox")

        // Not found by searching outside the Archive.
        selectSidebar("All")
        app.typeKey("f", modifierFlags: .command)
        app.typeText("SwiftUI")
        XCTAssertTrue(waitForText(in: window, containing: "No results", timeout: 5),
                      "Search outside the Archive found an archived item\n\(window.debugDescription)")
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])

        selectSidebar("Archive")
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Archived item isn't in the Archive\n\(window.debugDescription)")
        link.rightClick()
        app.menuItems["Bring Back"].click()
        XCTAssertTrue(link.waitForNonExistence(timeout: 5), "Brought-back item stayed in the Archive")
        XCTAssertTrue(waitForText(in: window, containing: "Nothing archived", timeout: 5))

        selectSidebar("Inbox")
        XCTAssertTrue(link.waitForExistence(timeout: 5), "Brought-back item isn't back in the Inbox")
    }

    @MainActor
    func testTidyUpMergesDuplicates() throws {
        launch()
        // Same page as the sample "SwiftUI by Example", with a tracking tag (Save Link allows it).
        let sheet = openCapture()
        paste("https://www.hackingwithswift.com/quick-start/swiftui/?utm_source=newsletter", into: sheet.textFields["Paste a link…"])
        XCTAssertTrue(sheet.buttons["Save Bookmark"].waitForExistence(timeout: 10))
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "Capture didn't close")

        app.typeKey("t", modifierFlags: [.command, .shift])   // File › Tidy Up… (the menu bar isn't clickable in UI tests)
        let tidy = window.sheets.firstMatch
        XCTAssertTrue(tidy.waitForExistence(timeout: 5), "Tidy Up didn't open")
        XCTAssertTrue(waitForText(in: tidy, containing: "1 link is saved more than once", timeout: 5),
                      "Duplicate not found\n\(tidy.debugDescription)")
        tidy.buttons["Merge"].click()
        XCTAssertTrue(waitForText(in: tidy, containing: "No duplicates found", timeout: 5),
                      "Merge didn't remove the copy\n\(tidy.debugDescription)")
        tidy.buttons["Done"].click()
        XCTAssertTrue(tidy.waitForNonExistence(timeout: 5))
        XCTAssertTrue(window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch.waitForExistence(timeout: 5),
                      "The kept copy is gone")
    }

    /// Ivan: in the Inbox strip, after acting on two picks the third never showed up.
    @MainActor
    func testRediscoverStripShowsEveryPick() throws {
        launch()
        XCTAssertTrue(waitForText(in: window, containing: "Remember this?", timeout: 10))
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.8)) }
        var seen: [String] = []
        for action in ["Keep", "Let Go", "Keep"] {
            settle()
            // The strip's title is the first text after "Remember this?".
            let texts = window.staticTexts.allElementsBoundByIndex.map { sidebarName($0) }
            let index = try XCTUnwrap(texts.firstIndex(of: "Remember this?"),
                                      "Strip gone after \(seen)\n\(window.debugDescription)")
            seen.append(texts[index + 1])
            window.buttons.matching(NSPredicate(format: "label == %@", action)).firstMatch.click()
        }
        settle()
        XCTAssertEqual(Set(seen).count, 3, "The strip didn't show three different picks: \(seen)")
        XCTAssertFalse(hasText(in: window, containing: "Remember this?"), "Strip still showing after three picks")
    }

    /// Rediscover: one pick at a time on top of the Inbox, three on the Rediscover page; once
    /// they're all kept or let go of, "That's all for today" — and the Inbox strip goes away.
    @MainActor
    func testRediscover() throws {
        launch()   // Inbox; the sample library has three links saved 2+ weeks ago, never opened
        XCTAssertTrue(waitForText(in: window, containing: "Remember this?", timeout: 10),
                      "No Rediscover strip in the Inbox\n\(window.debugDescription)")

        selectSidebar("Rediscover")
        let keep = window.buttons.matching(NSPredicate(format: "label == 'Keep'"))
        XCTAssertTrue(keep.firstMatch.waitForExistence(timeout: 5), window.debugDescription)
        XCTAssertEqual(keep.count, 3, "Rediscover should offer three links")

        // Rows slide away when done: wait for the list to settle before the next click.
        func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.6)) }
        keep.firstMatch.click()
        XCTAssertTrue(waitUntil(timeout: 5) { keep.count == 2 }, "A kept link stayed in today's list")
        settle()
        window.buttons.matching(NSPredicate(format: "label == 'Let Go'")).firstMatch.click()
        XCTAssertTrue(waitUntil(timeout: 5) { keep.count == 1 }, "A let-go link stayed in today's list\n\(window.debugDescription)")
        settle()
        keep.firstMatch.click()
        XCTAssertTrue(waitForText(in: window, containing: "That's all for today", timeout: 5),
                      "No end message after the last pick\n\(window.debugDescription)")
        // The sample library has nothing else old enough, so a new batch says so.
        settle()   // the end message slides in; clicking mid-animation can miss the button
        window.buttons["Show More"].click()
        XCTAssertTrue(waitForText(in: window, containing: "You've seen everything for today", timeout: 5),
                      "Show More didn't report there's nothing left\n\(window.debugDescription)")

        selectSidebar("Inbox")
        XCTAssertTrue(window.staticTexts.matching(titlePredicate("SwiftUI by Example")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(hasText(in: window, containing: "Remember this?"), "The strip stayed after today's picks were done")
    }

    /// ⇧⌘K toggles the floating Keyboard Shortcuts panel; it lists the real shortcuts.
    @MainActor
    func testShortcutsPanel() throws {
        launch()
        // UI tests launch the app in the background, and utility panels hide while their app
        // isn't active — a click in the window activates it.
        selectSidebar("All")
        app.typeKey("k", modifierFlags: [.command, .shift])
        let panel = app.windows["Keyboard Shortcuts"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "⇧⌘K didn't open the panel\n\(app.debugDescription)")
        XCTAssertTrue(hasText(in: panel, containing: "Mark as read / unread"), panel.debugDescription)
        XCTAssertTrue(hasText(in: panel, containing: "⇧⌘U"), panel.debugDescription)
        // Keys from different sections of the same column end at the same right edge.
        let search = panel.staticTexts["⌘F"].frame, read = panel.staticTexts["⇧⌘U"].frame
        XCTAssertEqual(search.maxX, read.maxX, accuracy: 1, "Keys don't line up across sections")

        app.typeKey("k", modifierFlags: [.command, .shift])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "⇧⌘K didn't hide the panel again")
    }

    /// The list view shows copies of the bookmarks' values (for scrolling speed) — an edit must
    /// still show up in its row, and select / delete / undo must work on rows.
    @MainActor
    func testListViewRows() throws {
        launch()
        selectSidebar("All")
        app.typeKey("2", modifierFlags: .command)
        defer { app.typeKey("1", modifierFlags: .command) }   // leave All in masonry, as the tests found it
        let title = window.descendants(matching: .any).matching(titlePredicate("SwiftUI by Example")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Row not in the list\n\(window.debugDescription)")

        title.rightClick()
        app.menuItems["Edit"].click()
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Edit panel didn't open from the list")
        let note = sheet.textViews.firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), sheet.debugDescription)
        note.click()
        app.typeKey("a", modifierFlags: .command)
        note.typeText("Edited in the list")
        sheet.buttons["Done"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
        XCTAssertTrue(waitForText(in: window, containing: "Edited in the list", timeout: 5),
                      "The row didn't update after the edit")

        // Select the row by its note (the title is a link that opens the browser), delete, undo.
        window.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@",
                                                "Edited in the list", "Edited in the list")).firstMatch.click()
        app.typeKey(.delete, modifierFlags: .command)
        let dialog = window.sheets.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout: 5), "⌘⌫ didn't ask for confirmation")
        dialog.buttons["Move to Trash"].click()
        XCTAssertTrue(waitUntil(timeout: 5) { !self.hasText(in: self.window, containing: "Edited in the list") },
                      "⌘⌫ didn't delete the selected row")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForText(in: window, containing: "Edited in the list", timeout: 5),
                      "⌘Z didn't bring the row back")
    }

    @MainActor
    func testSearch() throws {
        launch()
        selectSidebar("All")
        app.typeKey("f", modifierFlags: .command)
        app.typeText("jazz")
        XCTAssertTrue(waitForText(in: window, containing: "Miles Davis", timeout: 5), "Search didn't find the jazz bookmark")
        XCTAssertTrue(waitUntil(timeout: 5) { !self.hasText(in: self.window, containing: "Figma") }, "Unrelated bookmarks still showing")
        app.typeKey("a", modifierFlags: .command)
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(waitForText(in: window, containing: "Figma", timeout: 5), "Clearing the search didn't bring everything back")
    }

    /// Search, Save as Smart Folder, then the smart folder keeps the search when reopened;
    /// deleting it leaves the items alone.
    @MainActor
    func testSmartFolder() throws {
        launch()
        selectSidebar("All")
        app.typeKey("f", modifierFlags: .command)
        app.typeText("jazz")
        XCTAssertTrue(waitForText(in: window, containing: "Miles Davis", timeout: 5))

        let save = window.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Save as Smart Folder' OR title == 'Save as Smart Folder'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "No Save as Smart Folder button\n\(window.debugDescription)")
        save.click()
        let alert = window.sheets.firstMatch.exists ? window.sheets.firstMatch : app.dialogs.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), app.debugDescription)
        let field = alert.textFields.firstMatch
        XCTAssertEqual(field.value as? String, "jazz", "The name should start from the search")
        field.click()
        app.typeKey("a", modifierFlags: .command)
        app.typeText("Jazz picks")
        alert.buttons["Save"].click()

        let sidebar = app.outlines.firstMatch
        XCTAssertTrue(sidebar.staticTexts["Jazz picks"].waitForExistence(timeout: 5), "Smart folder not in the sidebar\n\(sidebar.debugDescription)")
        XCTAssertTrue(waitUntil(timeout: 5) { !self.hasText(in: self.window, containing: "Figma") }, "Smart folder shows unrelated items")

        // Away and back: everything in All, then only the saved search again.
        selectSidebar("All")
        XCTAssertTrue(waitForText(in: window, containing: "Figma", timeout: 5))
        sidebar.staticTexts["Jazz picks"].click()
        XCTAssertTrue(waitForText(in: window, containing: "Miles Davis", timeout: 5))
        XCTAssertTrue(waitUntil(timeout: 5) { !self.hasText(in: self.window, containing: "Figma") }, "Reopening lost the search")

        // Deleting it removes only the smart folder.
        sidebar.staticTexts["Jazz picks"].rightClick()
        contextMenuItem("Delete Smart Folder").click()
        XCTAssertTrue(waitUntil(timeout: 5) { !sidebar.staticTexts["Jazz picks"].exists }, "Smart folder not deleted")
        selectSidebar("All")
        XCTAssertTrue(waitForText(in: window, containing: "Miles Davis", timeout: 5), "Deleting the smart folder touched its items")
    }

    /// Main menu: a collapsible section, reordered with Organize's up/down buttons (no drag & drop),
    /// and the order is kept across launches. (Uses the app's real settings, so it restores the order.)
    @MainActor
    func testMainMenuSection() throws {
        let defaultOrder = ["Inbox", "Favorites", "Wishlist", "All", "Rediscover", "Archive", "Trash"]
        func mainMenuOrder() -> [String] {
            guard let root = try? app.outlines.firstMatch.snapshot() else { return [] }
            var names: [String] = []
            func walk(_ node: XCUIElementSnapshot) {
                if node.elementType == .staticText {
                    let name = sidebarName(node)
                    if defaultOrder.contains(name) && !names.contains(name) { names.append(name) }
                }
                node.children.forEach(walk)
            }
            walk(root)
            return names
        }
        func control(_ label: String) -> XCUIElement {
            window.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        }

        launch()
        let sidebar = app.outlines.firstMatch
        XCTAssertTrue(sidebar.staticTexts["Main menu"].waitForExistence(timeout: 5), "No Main menu header\n\(sidebar.debugDescription)")
        // The tests share the real app's settings: start from whatever order is saved (the user
        // may have their own) and put exactly that back at the end.
        let original = mainMenuOrder()
        XCTAssertEqual(Set(original), Set(defaultOrder), "Main menu items missing: \(original)")
        let (first, second) = (original[0], original[1])

        // Organize: the second item moves up above the first.
        window.buttons["Organize"].click()
        let secondUp = control("Move \(second) up")
        XCTAssertTrue(secondUp.waitForExistence(timeout: 5), "No Main menu controls in Organize\n\(sidebar.debugDescription)")
        XCTAssertFalse(control("Move \(first) up").isEnabled, "The first row can't move further up")
        secondUp.click()
        XCTAssertTrue(waitUntil(timeout: 3) { mainMenuOrder().prefix(2) == [second, first] },
                      "\(second) didn't move up: \(mainMenuOrder())")
        window.buttons["Done"].click()
        XCTAssertTrue(waitUntil(timeout: 3) { !control("Move Inbox up").exists }, "Organize controls stayed after Done")

        // Kept after a relaunch.
        app.terminate()
        launch()
        XCTAssertEqual(Array(mainMenuOrder().prefix(2)), [second, first], "The new order wasn't kept after relaunching")

        // Collapse and expand with the header's disclosure button.
        let header = sidebar.staticTexts["Main menu"]
        header.hover()
        let toggle = sidebar.disclosureTriangles.firstMatch.exists ? sidebar.disclosureTriangles.firstMatch
                                                                  : sidebar.buttons.firstMatch
        toggle.click()
        XCTAssertTrue(waitUntil(timeout: 3) { mainMenuOrder().isEmpty }, "Main menu didn't collapse\n\(sidebar.debugDescription)")
        header.hover()
        toggle.click()
        XCTAssertTrue(waitUntil(timeout: 3) { mainMenuOrder().count == defaultOrder.count }, "Main menu didn't expand")

        // Put the original order back.
        window.buttons["Organize"].click()
        XCTAssertTrue(control("Move \(first) up").waitForExistence(timeout: 5))
        control("Move \(first) up").click()
        window.buttons["Done"].click()
        XCTAssertTrue(waitUntil(timeout: 3) { mainMenuOrder() == original }, "Order not restored: \(mainMenuOrder())")
    }

    /// Watching a price puts the item in Favorites, where the Watched chip filters to watched items;
    /// archiving it ends the watch, and bringing it back doesn't restart it.
    @MainActor
    func testWatchedInFavorites() throws {
        launch(["-priceWatchEnabled", "YES"])
        selectSidebar("Wishlist")
        let sony = window.staticTexts.matching(titlePredicate("Sony WH-1000XM5")).firstMatch
        XCTAssertTrue(sony.waitForExistence(timeout: 10))
        sony.rightClick()
        app.menuItems["Watch Price"].click()

        selectSidebar("Favorites")
        XCTAssertTrue(sony.waitForExistence(timeout: 5), "A watched item isn't in Favorites\n\(window.debugDescription)")
        let chip = window.buttons["Watched"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "No Watched chip in Favorites\n\(window.debugDescription)")
        chip.click()
        XCTAssertTrue(sony.waitForExistence(timeout: 3), "The Watched chip hid a watched item")
        chip.click()

        sony.rightClick()
        app.menuItems["Archive"].click()
        XCTAssertTrue(sony.waitForNonExistence(timeout: 5))
        XCTAssertFalse(chip.exists, "Watched chip still shown with nothing watched")
        selectSidebar("Archive")
        XCTAssertTrue(sony.waitForExistence(timeout: 5))
        sony.rightClick()
        app.menuItems["Bring Back"].click()
        selectSidebar("Favorites")
        XCTAssertTrue(sony.waitForExistence(timeout: 5), "Brought-back item left Favorites")
        sony.rightClick()
        XCTAssertTrue(app.menuItems["Watch Price"].waitForExistence(timeout: 3),
                      "Bringing the item back restarted its watch\n\(app.menus.firstMatch.debugDescription)")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testSettingsTabs() throws {
        launch()
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows.matching(NSPredicate(format: "identifier CONTAINS[c] 'settings' OR title IN %@", ["General", "Display", "Wishlist", "Library", "Tags", "Sync"])).firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), app.debugDescription)
        for tab in ["Display", "Wishlist", "Library", "Tags", "Sync", "General"] {
            let button = app.toolbars.buttons[tab].exists ? app.toolbars.buttons[tab] : app.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 5), "No \(tab) tab")
            button.click()
        }
        app.typeKey("w", modifierFlags: .command)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testKeyboardAndReader() throws {
        launch()
        selectSidebar("All")
        let title = window.staticTexts.matching(titlePredicate("Figma")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.click()
        for key in [XCUIKeyboardKey.downArrow, .rightArrow, .downArrow, .leftArrow, .upArrow] {
            app.typeKey(key, modifierFlags: [])
        }
        app.typeKey(.space, modifierFlags: [])        // reader for the selected bookmark
        RunLoop.current.run(until: Date().addingTimeInterval(4))
        app.typeKey(.escape, modifierFlags: [])       // close the reader
        app.typeKey(.escape, modifierFlags: [])       // clear the selection
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(window.exists)
    }

    @MainActor
    func testLongMasonryLoadsMoreCards() throws {
        launch(["-stressItems", "1000"])
        selectSidebar("All")
        app.typeKey("1", modifierFlags: .command)
        // Without batch loading at most 150 different cards could ever appear (the first batch).
        let firstScreen = visibleItems()
        XCTAssertFalse(firstScreen.isEmpty, window.debugDescription)
        var seen = firstScreen
        let point = window.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.55))
        var scrolls = 0
        while seen.count < 400 && scrolls < 80 {
            point.scroll(byDeltaX: 0, deltaY: -1500)
            seen.formUnion(visibleItems())
            scrolls += 1
        }
        XCTAssertGreaterThanOrEqual(seen.count, 400, "Only \(seen.count) different cards after \(scrolls) scrolls — batches didn't load")
        // Back to the top: the first cards are there again.
        for _ in 0..<(scrolls + 5) { point.scroll(byDeltaX: 0, deltaY: 6000) }
        XCTAssertFalse(visibleItems().isDisjoint(with: firstScreen), "Scrolling back up didn't return to the first cards")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Stress items are titled "<number> …"; card dates ("20 Oct 2026") are ignored. Read from
    /// one snapshot — lazy cards come and go while scrolling, so element-by-element reads race.
    private func visibleItems() -> Set<Int> {
        guard let root = try? window.snapshot() else { return [] }
        let date = try? NSRegularExpression(pattern: #"^\d+ [A-Z][a-z]{2} \d{4}$"#)
        var items = Set<Int>()
        func walk(_ node: XCUIElementSnapshot) {
            if node.elementType == .staticText, let text = node.value as? String, let first = text.first, first.isNumber,
               date?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil,
               let number = Int(text.prefix(while: \.isNumber)) {
                items.insert(number)
            }
            node.children.forEach(walk)
        }
        walk(root)
        return items
    }

    // MARK: - Helpers

    /// Pastes like a user would (typing drops characters such as ":" on some keyboard layouts).
    /// The user's clipboard is restored afterwards.
    private func paste(_ text: String, into field: XCUIElement) {
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        field.click()
        app.typeKey("v", modifierFlags: .command)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        pasteboard.clearContents()
        if let saved { pasteboard.setString(saved, forType: .string) }
    }

    /// Card titles expose their text as the element's value, not its label.
    private func titlePredicate(_ prefix: String) -> NSPredicate {
        NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", prefix, prefix)
    }

    /// The open context menu's item — the menu bar has items with the same names (Edit › Delete).
    private func contextMenuItem(_ title: String) -> XCUIElement {
        let matches = app.menuItems.matching(NSPredicate(format: "title == %@", title)).allElementsBoundByIndex
        return matches.first(where: \.isHittable) ?? app.menuItems[title].firstMatch
    }

    private func openCapture() -> XCUIElement {
        app.typeKey("t", modifierFlags: .command)
        let sheet = window.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "⌘T didn't open capture")
        return sheet
    }

    private func selectSidebar(_ name: String) {
        let texts = app.outlines.firstMatch.staticTexts
        guard let index = texts.allElementsBoundByIndex.firstIndex(where: {
            sidebarName($0) == name
        }) else { return XCTFail("\(name) not in the sidebar\n\(app.outlines.firstMatch.debugDescription)") }
        texts.element(boundBy: index).click()
    }

    private func hasText(in element: XCUIElement, containing text: String) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", text, text)
        return element.staticTexts.matching(predicate).firstMatch.exists
            || element.textFields.matching(predicate).firstMatch.exists
    }

    private func waitForText(in element: XCUIElement, containing text: String, timeout: TimeInterval) -> Bool {
        waitUntil(timeout: timeout) { self.hasText(in: element, containing: text) }
    }

    private func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        return condition()
    }
}

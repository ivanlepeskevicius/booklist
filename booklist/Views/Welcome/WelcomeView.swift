import SwiftUI
import KeyboardShortcuts

/// First-launch welcome: three short steps, one page, closable at any time.
struct WelcomeView: View {
    /// Closes the sheet and opens File › Import Bookmarks….
    let onImport: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to booklist")
                    .font(.largeTitle.bold())
                Text("A calm place for the links you want to come back to.")
                    .foregroundStyle(.secondary)
            }

            step(1, icon: "keyboard", title: "Save from anywhere",
                 text: "Press your shortcut in any app to save the page you're on.") {
                KeyboardShortcuts.Recorder(for: .captureFromAnywhere)
            }
            step(2, icon: "square.and.arrow.up", title: "Or use the Share menu",
                 text: "In Safari and most apps: Share › booklist.")
            step(3, icon: "tray", title: "Organize later",
                 text: "New links wait in the Inbox until you have a minute to file them. A few samples are there to try.")

            Divider()

            HStack(alignment: .firstTextBaseline) {
                Text("Already have bookmarks? You can import them from your browser, Amazon or AliExpress any time.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Import…", action: onImport)
                    .buttonStyle(.link)
            }

            HStack {
                Spacer()
                Button("Get Started") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(28)
        .frame(width: 480)
    }

    private func step(
        _ number: Int, icon: String, title: String, text: String,
        @ViewBuilder action: () -> some View = { EmptyView() }
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(number). \(title)")
                    .font(.headline)
                Text(text)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                action()
            }
        }
    }
}

#Preview {
    WelcomeView(onImport: {})
}

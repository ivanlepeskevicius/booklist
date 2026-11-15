import SwiftUI

/// A folder row in the sidebar's organize mode: buttons to move it up/down among its siblings,
/// nest it inside another folder, or bring it back to the top level — a dependable alternative to
/// drag & drop. Every folder is listed (no collapsed groups) with its nesting shown by indentation.
struct FolderOrganizeRow: View {
    let folder: Folder
    let depth: Int
    let allFolders: [Folder]

    var body: some View {
        HStack(spacing: 6) {
            Label {
                Text(folder.name).lineLimit(1)
            } icon: {
                if isSFSymbolName(folder.icon) {
                    Image(systemName: folder.icon).foregroundStyle(Color(hex: folder.color))
                } else {
                    Text(folder.icon)
                }
            }
            .padding(.leading, CGFloat(depth) * 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            controls
        }
        .padding(.vertical, 1)
    }

    private var controls: some View {
        HStack(spacing: 2) {
            control("chevron.up", "Move \(folder.name) up",
                    enabled: FolderTree.canShift(folder, by: -1, folders: allFolders)) {
                FolderTree.shift(folder, by: -1, folders: allFolders)
            }
            control("chevron.down", "Move \(folder.name) down",
                    enabled: FolderTree.canShift(folder, by: 1, folders: allFolders)) {
                FolderTree.shift(folder, by: 1, folders: allFolders)
            }

            // Full paths, in sidebar order, so same-named subfolders can be told apart.
            let targets = FolderTree.flattened(allFolders)
                .filter { FolderTree.canMove(folder, into: $0.folder, folders: allFolders) }
            Menu {
                ForEach(targets, id: \.folder.id) { target in
                    Button(target.path) {
                        withAnimation { _ = FolderTree.move(folder, into: target.folder, folders: allFolders) }
                    }
                }
            } label: {
                // A titled Label shown icon-only: the title is what VoiceOver reads. (An
                // accessibilityLabel on the menu became its title; on the image it was ignored, and
                // VoiceOver read the symbol's name, "Arrow turning down then right".)
                Label("Nest \(folder.name) in…", systemImage: "arrow.turn.down.right")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(targets.isEmpty)
            .help("Put \(folder.name) inside another folder")

            control("arrow.up.to.line", "Move \(folder.name) to the top level",
                    enabled: folder.parent != nil) {
                FolderTree.moveToTopLevel(folder, folders: allFolders)
            }
            .opacity(folder.parent == nil ? 0 : 1)   // keeps the columns aligned
        }
        .font(.system(size: 11, weight: .semibold))
    }

    private func control(_ icon: String, _ label: String, enabled: Bool,
                         action: @escaping () -> Bool) -> some View {
        Button {
            withAnimation { _ = action() }
        } label: {
            Image(systemName: icon)
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(label)
        .accessibilityLabel(label)
    }
}

import SwiftUI

/// Tag chips above the content. Collapsed (the default) it's one scrolling row of the tags used in
/// the current view. Expanded it wraps and also lists every other tag below a divider, so the user
/// can see which tags exist without opening an editor.
struct TagFilterBar: View {
    /// Tags on items in the current view (plus any still selected) — these filter.
    let used: [Tag]
    /// All other tags. Shown for reference only: filtering by them would always show nothing.
    let unused: [Tag]
    @Binding var selectedTagIDs: Set<UUID>
    /// The "Favorites" chip, shown first. nil = no chip (the view has no favorites).
    var favoritesOnly: Binding<Bool>? = nil
    /// The "Unread" chip, after Favorites. nil = no chip (the view has no unread links).
    var unreadOnly: Binding<Bool>? = nil
    /// The "Price dropped" chip, after Unread. nil = no chip (nothing in the view got cheaper).
    var priceDropsOnly: Binding<Bool>? = nil
    /// The "Watched" chip, after Price dropped (Favorites only). nil = no chip.
    var watchedOnly: Binding<Bool>? = nil
    /// The Filter menu (also saved by smart folders). `priceUnder` nil = not offered (no prices here).
    var priceUnder: Binding<Decimal?>? = nil
    var notOpened: Binding<SmartFilter.NotOpened?>? = nil
    var site: Binding<String?>? = nil
    /// The view's websites, most items first.
    var sites: [String] = []
    var currencySymbol = "€"

    @State private var isExpanded = false

    static let priceSteps = [10, 25, 50, 100, 250, 500]

    /// Tags on items in the view, or still selected (so a selected chip can always be turned off),
    /// filter; the rest are listed for reference. Both keep `tags`' order.
    static func split(_ tags: [Tag], usedIn scopedTagIDs: Set<UUID>,
                      selected: Set<UUID>) -> (used: [Tag], unused: [Tag]) {
        var used: [Tag] = [], unused: [Tag] = []
        for tag in tags {
            if scopedTagIDs.contains(tag.id) || selected.contains(tag.id) { used.append(tag) } else { unused.append(tag) }
        }
        return (used, unused)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            filterMenu
            filterContent
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private var filterContent: some View {
        Group {
            if isExpanded {
                // Grows with the tags up to a limit, then scrolls.
                ViewThatFits(in: .vertical) {
                    expandedContent
                    ScrollView { expandedContent }.frame(height: 180)
                }
            } else {
                collapsedContent
            }
        }
    }

    private var collapsedContent: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let favoritesOnly { favoritesChip(favoritesOnly) }
                    if let unreadOnly { unreadChip(unreadOnly) }
                    if let priceDropsOnly { priceDropChip(priceDropsOnly) }
                    if let watchedOnly { watchedChip(watchedOnly) }
                    activeFilterChips
                    if used.isEmpty && !unused.isEmpty {
                        Text("No tags in this view")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(used) { filterChip($0) }
                }
            }
            if !unused.isEmpty { toggleButton }
        }
    }

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                FlowLayout(spacing: 6) {
                    if let favoritesOnly { favoritesChip(favoritesOnly) }
                    if let unreadOnly { unreadChip(unreadOnly) }
                    if let priceDropsOnly { priceDropChip(priceDropsOnly) }
                    if let watchedOnly { watchedChip(watchedOnly) }
                    activeFilterChips
                    if used.isEmpty {
                        Text("No tags in this view")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 4)
                    }
                    ForEach(used) { filterChip($0) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                toggleButton
            }
            Divider()
            Text("Other tags")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            FlowLayout(spacing: 6) { ForEach(unused) { referenceChip($0) } }
        }
    }

    private var toggleButton: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 3) {
                Text(isExpanded ? "Less" : "All tags")
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isExpanded ? "Show only the tags used here" : "Show all \(used.count + unused.count) tags")
    }

    private func filterChip(_ tag: Tag) -> some View {
        let isSelected = selectedTagIDs.contains(tag.id)
        return Button {
            if isSelected { selectedTagIDs.remove(tag.id) }
            else { selectedTagIDs.insert(tag.id) }
        } label: {
            Text("#\(tag.name)")
                .font(.caption)
                .fontWeight(isSelected ? .semibold : .regular)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    isSelected
                        ? Color(hex: tag.color)
                        : Color(hex: tag.color).opacity(0.12),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? .white : Color(hex: tag.color))
        }
        .buttonStyle(.plain)
    }

    private func favoritesChip(_ isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Label("Favorites", systemImage: isOn.wrappedValue ? "heart.fill" : "heart")
                .font(.caption)
                .fontWeight(isOn.wrappedValue ? .semibold : .regular)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(isOn.wrappedValue ? Color.pink : Color.pink.opacity(0.12), in: Capsule())
                .foregroundStyle(isOn.wrappedValue ? .white : Color.pink)
        }
        .buttonStyle(.plain)
        .help(isOn.wrappedValue ? "Show everything" : "Show only favorites")
    }

    private func unreadChip(_ isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Label("Unread", systemImage: isOn.wrappedValue ? "circle.fill" : "circle")
                .font(.caption)
                .fontWeight(isOn.wrappedValue ? .semibold : .regular)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(isOn.wrappedValue ? Color.blue : Color.blue.opacity(0.12), in: Capsule())
                .foregroundStyle(isOn.wrappedValue ? .white : Color.blue)
        }
        .buttonStyle(.plain)
        .help(isOn.wrappedValue ? "Show everything" : "Show only unread links")
    }

    private func priceDropChip(_ isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Label("Price dropped", systemImage: "arrow.down.circle")
                .font(.caption)
                .fontWeight(isOn.wrappedValue ? .semibold : .regular)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(isOn.wrappedValue ? Color.green : Color.green.opacity(0.12), in: Capsule())
                .foregroundStyle(isOn.wrappedValue ? .white : Color.green)
        }
        .buttonStyle(.plain)
        .help(isOn.wrappedValue ? "Show everything" : "Show only items that got cheaper")
    }

    private func watchedChip(_ isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Label("Watched", systemImage: "eye")
                .font(.caption)
                .fontWeight(isOn.wrappedValue ? .semibold : .regular)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(isOn.wrappedValue ? Color.accentColor : Color.accentColor.opacity(0.12), in: Capsule())
                .foregroundStyle(isOn.wrappedValue ? .white : Color.accentColor)
        }
        .buttonStyle(.plain)
        .help(isOn.wrappedValue ? "Show all favorites" : "Show only items whose price is watched")
    }

    // MARK: - Filter menu

    private var filterMenu: some View {
        Menu {
            if let priceUnder {
                Menu("Price Under") {
                    ForEach(Self.priceSteps, id: \.self) { amount in
                        Toggle("\(currencySymbol)\(amount)", isOn: Binding(
                            get: { priceUnder.wrappedValue == Decimal(amount) },
                            set: { priceUnder.wrappedValue = $0 ? Decimal(amount) : nil }))
                    }
                }
            }
            if let notOpened {
                Menu("Not Opened") {
                    ForEach(SmartFilter.NotOpened.allCases, id: \.self) { choice in
                        Toggle(choice.title, isOn: Binding(
                            get: { notOpened.wrappedValue == choice },
                            set: { notOpened.wrappedValue = $0 ? choice : nil }))
                    }
                }
            }
            if let site {
                let choices = site.wrappedValue.map { current in sites.contains(current) ? sites : [current] + sites } ?? sites
                if !choices.isEmpty {
                    Menu("Website") {
                        ForEach(choices, id: \.self) { host in
                            Toggle(host, isOn: Binding(
                                get: { site.wrappedValue == host },
                                set: { site.wrappedValue = $0 ? host : nil }))
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.top, 2)
        .help("More filters: price, not opened, website")
        .accessibilityLabel("Filter")
    }

    /// One removable chip per Filter-menu choice that's on.
    @ViewBuilder
    private var activeFilterChips: some View {
        if let priceUnder, let amount = priceUnder.wrappedValue {
            removableChip("Under \(currencySymbol)\(amount)") { priceUnder.wrappedValue = nil }
        }
        if let notOpened, let choice = notOpened.wrappedValue {
            removableChip(choice.title) { notOpened.wrappedValue = nil }
        }
        if let site, let host = site.wrappedValue {
            removableChip(host) { site.wrappedValue = nil }
        }
    }

    private func removableChip(_ title: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "xmark").imageScale(.small)
            }
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.accentColor, in: Capsule())
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .help("Remove this filter")
    }

    /// Outlined and muted: visibly a tag, but clearly not one that filters this view.
    private func referenceChip(_ tag: Tag) -> some View {
        Text("#\(tag.name)")
            .font(.caption)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .overlay(Capsule().strokeBorder(Color(hex: tag.color).opacity(0.35)))
            .foregroundStyle(Color(hex: tag.color).opacity(0.75))
            .help("No items here have this tag")
    }
}

/// Lays subviews out left to right, wrapping onto a new line when the width runs out.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(for: subviews, width: proposal.width ?? .infinity)
        let width = frames.map(\.maxX).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(for: subviews, width: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(for subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }
}

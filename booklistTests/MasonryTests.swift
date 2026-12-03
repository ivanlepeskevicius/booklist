import Testing
import SwiftUI
@testable import booklist

// MARK: - MasonryLayout.itemWidth

struct MasonryItemWidthTests {

    @Test("Three columns with 12pt spacing")
    func threeColumnWidth() {
        let layout = MasonryLayout(columns: 3, spacing: 12)
        let expected: CGFloat = (300 - 12 * 2) / 3
        #expect(layout.itemWidth(in: 300) == expected)
    }

    @Test("Single column fills full width")
    func singleColumnWidth() {
        let layout = MasonryLayout(columns: 1, spacing: 12)
        #expect(layout.itemWidth(in: 400) == 400)
    }

    @Test("Five columns with spacing")
    func fiveColumnWidth() {
        let layout = MasonryLayout(columns: 5, spacing: 12)
        let expected: CGFloat = (500 - 12 * 4) / 5
        #expect(layout.itemWidth(in: 500) == expected)
    }

    @Test("Zero total width returns non-positive value safely")
    func zeroTotalWidth() {
        let layout = MasonryLayout(columns: 3, spacing: 12)
        #expect(layout.itemWidth(in: 0) <= 0)
    }

    @Test("Item width is always positive across common screen widths")
    func positiveWidthOnRealScreens() {
        let screenWidths: [CGFloat] = [800, 1024, 1280, 1440, 1920, 2560, 3840]
        for width in screenWidths {
            for cols in 1...5 {
                let w = MasonryLayout(columns: cols, spacing: 12).itemWidth(in: width)
                #expect(w > 0, "Expected positive width for \(cols) columns at \(width)pt")
            }
        }
    }

    @Test("Two-column cards are wider than four-column cards at the same total width")
    func columnWidthRatio() {
        let total: CGFloat = 1200
        let two  = MasonryLayout(columns: 2, spacing: 12).itemWidth(in: total)
        let four = MasonryLayout(columns: 4, spacing: 12).itemWidth(in: total)
        #expect(two > four)
    }
}

// MARK: - MasonryLayout.shortestColumn

struct MasonryShortestColumnTests {

    @Test("All equal heights — returns index 0")
    func allEqual() {
        let layout = MasonryLayout(columns: 3, spacing: 12)
        #expect(layout.shortestColumn(in: [100, 100, 100]) == 0)
    }

    @Test("Middle column is shortest")
    func middleShortest() {
        let layout = MasonryLayout(columns: 3, spacing: 12)
        #expect(layout.shortestColumn(in: [200, 50, 150]) == 1)
    }

    @Test("Last column is shortest")
    func lastShortest() {
        let layout = MasonryLayout(columns: 3, spacing: 12)
        #expect(layout.shortestColumn(in: [300, 250, 10]) == 2)
    }

    @Test("Single column always returns 0")
    func singleColumn() {
        let layout = MasonryLayout(columns: 1, spacing: 12)
        #expect(layout.shortestColumn(in: [999]) == 0)
    }

    @Test("Five columns — correctly identifies minimum")
    func fiveColumns() {
        let heights: [CGFloat] = [500, 200, 800, 100, 600]
        let layout = MasonryLayout(columns: 5, spacing: 12)
        #expect(layout.shortestColumn(in: heights) == 3)
    }

    @Test("Stress: 1000 random height arrays all find the true minimum")
    func stressFindsMinimum() {
        let layout = MasonryLayout(columns: 5, spacing: 12)
        for _ in 0..<1_000 {
            let heights: [CGFloat] = (0..<5).map { _ in CGFloat.random(in: 0...2_000) }
            let expected = heights.indices.min(by: { heights[$0] < heights[$1] })!
            #expect(layout.shortestColumn(in: heights) == expected)
        }
    }
}

// MARK: - MasonryLayout.columnCount

struct MasonryColumnCountTests {

    @Test("Scale below 0.80 → 5 columns")
    func fiveColumns() {
        #expect(MasonryLayout.columnCount(for: 0.60) == 5)
        #expect(MasonryLayout.columnCount(for: 0.79) == 5)
    }

    @Test("Boundary 0.80 → 4 columns")
    func boundaryAtEighty() {
        #expect(MasonryLayout.columnCount(for: 0.80) == 4)
    }

    @Test("0.80 ≤ scale < 0.95 → 4 columns")
    func fourColumns() {
        #expect(MasonryLayout.columnCount(for: 0.87) == 4)
        #expect(MasonryLayout.columnCount(for: 0.94) == 4)
    }

    @Test("Boundary 0.95 → 3 columns")
    func boundaryAtNinetyFive() {
        #expect(MasonryLayout.columnCount(for: 0.95) == 3)
    }

    @Test("Default scale 1.0 → 3 columns")
    func defaultScale() {
        #expect(MasonryLayout.columnCount(for: 1.0) == 3)
    }

    @Test("0.95 ≤ scale < 1.15 → 3 columns")
    func threeColumns() {
        #expect(MasonryLayout.columnCount(for: 1.10) == 3)
        #expect(MasonryLayout.columnCount(for: 1.14) == 3)
    }

    @Test("Boundary 1.15 → 2 columns")
    func boundaryAtOnePointFifteen() {
        #expect(MasonryLayout.columnCount(for: 1.15) == 2)
    }

    @Test("1.15 ≤ scale < 1.35 → 2 columns")
    func twoColumns() {
        #expect(MasonryLayout.columnCount(for: 1.25) == 2)
        #expect(MasonryLayout.columnCount(for: 1.34) == 2)
    }

    @Test("Boundary 1.35 → 1 column")
    func boundaryAtOnePointThirtyFive() {
        #expect(MasonryLayout.columnCount(for: 1.35) == 1)
    }

    @Test("Maximum slider value 1.60 → 1 column")
    func maxSlider() {
        #expect(MasonryLayout.columnCount(for: 1.60) == 1)
    }

    @Test("Column count is always 1–5 for any slider value in the allowed range")
    func alwaysValidRange() {
        for scale in stride(from: 0.6, through: 1.6, by: 0.01) {
            let count = MasonryLayout.columnCount(for: scale)
            #expect(count >= 1 && count <= 5, "Unexpected column count \(count) for scale \(scale)")
        }
    }
}

// MARK: - Layout simulation (stress)

struct MasonryLayoutSimulationTests {

    private func simulate(items: Int, columns: Int, spacing: CGFloat = 12) -> [CGFloat] {
        let layout = MasonryLayout(columns: columns, spacing: spacing)
        var colHeights = [CGFloat](repeating: 0, count: columns)
        for _ in 0..<items {
            let col = layout.shortestColumn(in: colHeights)
            colHeights[col] += CGFloat.random(in: 60...500) + spacing
        }
        return colHeights
    }

    @Test("Zero items — all column heights remain zero")
    func zeroItems() {
        for cols in 1...5 {
            let heights = simulate(items: 0, columns: cols)
            #expect(heights.allSatisfy { $0 == 0 })
        }
    }

    @Test("Single item — exactly one column becomes non-zero")
    func singleItem() {
        for cols in 1...5 {
            let heights = simulate(items: 1, columns: cols)
            #expect(heights.filter { $0 > 0 }.count == 1)
        }
    }

    @Test("Column heights never go negative")
    func neverNegative() {
        for cols in 1...5 {
            let heights = simulate(items: 500, columns: cols)
            #expect(heights.allSatisfy { $0 >= 0 })
        }
    }

    @Test("All columns receive items when item count ≥ column count")
    func allColumnsReceiveItems() {
        for cols in 1...5 {
            let heights = simulate(items: cols * 10, columns: cols)
            #expect(heights.allSatisfy { $0 > 0 }, "A column stayed empty for \(cols)-column layout")
        }
    }

    @Test("Stress: 1000 items across 3 columns — heights stay roughly balanced")
    func stressBalanced() {
        let heights = simulate(items: 1_000, columns: 3)
        let maxH = heights.max()!
        let minH = heights.min()!
        // Greedy shortest-column should keep all columns within 10 % of each other
        #expect((maxH - minH) / maxH < 0.10, "Columns diverged: \(heights)")
    }

    @Test("Stress: 5000 items across 5 columns — no crash, all heights positive")
    func stressLarge() {
        let heights = simulate(items: 5_000, columns: 5)
        #expect(heights.allSatisfy { $0 > 0 })
    }

    @Test("Stress: all column counts with 200 items — correct number of column buckets")
    func stressAllColumnCounts() {
        for cols in 1...5 {
            let heights = simulate(items: 200, columns: cols)
            #expect(heights.count == cols)
            #expect(heights.allSatisfy { $0 > 0 })
        }
    }
}

// MARK: - MasonryNavigation

/// Two columns with uneven heights:
///
///     ┌───┐ ┌───┐
///     │ A │ │ B │
///     │   │ └───┘
///     └───┘ ┌───┐
///     ┌───┐ │ D │
///     │ C │ │   │
///     └───┘ │   │
///           └───┘
struct MasonryNavigationTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    var frames: [UUID: CGRect] {
        [
            a: CGRect(x: 0,   y: 0,   width: 100, height: 200),
            c: CGRect(x: 0,   y: 212, width: 100, height: 100),
            b: CGRect(x: 112, y: 0,   width: 100, height: 100),
            d: CGRect(x: 112, y: 112, width: 100, height: 300),
        ]
    }

    @Test("Down moves to the next card in the same column")
    func down() {
        #expect(MasonryNavigation.neighbor(of: a, direction: .down, frames: frames) == c)
        #expect(MasonryNavigation.neighbor(of: b, direction: .down, frames: frames) == d)
    }

    @Test("Up moves to the previous card in the same column")
    func up() {
        #expect(MasonryNavigation.neighbor(of: c, direction: .up, frames: frames) == a)
    }

    @Test("Moving past the edge returns nil")
    func edges() {
        #expect(MasonryNavigation.neighbor(of: c, direction: .down, frames: frames) == nil)
        #expect(MasonryNavigation.neighbor(of: a, direction: .up, frames: frames) == nil)
        #expect(MasonryNavigation.neighbor(of: a, direction: .left, frames: frames) == nil)
        #expect(MasonryNavigation.neighbor(of: b, direction: .right, frames: frames) == nil)
    }

    @Test("Right picks the card in the next column closest vertically")
    func right() {
        // A's centre (y 100) is nearer B (50) than D (262)
        #expect(MasonryNavigation.neighbor(of: a, direction: .right, frames: frames) == b)
        // C's centre (y 262) lines up with D
        #expect(MasonryNavigation.neighbor(of: c, direction: .right, frames: frames) == d)
    }

    @Test("Left picks the card in the previous column closest vertically")
    func left() {
        #expect(MasonryNavigation.neighbor(of: d, direction: .left, frames: frames) == c)
        #expect(MasonryNavigation.neighbor(of: b, direction: .left, frames: frames) == a)
    }

    @Test("Unknown card returns nil")
    func unknownID() {
        #expect(MasonryNavigation.neighbor(of: UUID(), direction: .down, frames: frames) == nil)
    }
}

// MARK: - CardSize presets

struct CardSizeTests {

    @Test("Presets map to 5, 3, 2 and 1 columns")
    func presetColumns() {
        let columns = CardSize.allCases.map { MasonryLayout.columnCount(for: $0.scale) }
        #expect(columns == [5, 3, 2, 1])
    }

    @Test("matching finds the preset for its own scale and nil between presets")
    func matching() {
        #expect(CardSize.matching(1.0) == .medium)
        #expect(CardSize.matching(1.5) == .extraLarge)
        #expect(CardSize.matching(0.9) == nil)   // slider value between Small and Medium
    }

    @Test("Stepping moves to the neighbouring preset")
    func stepBetweenPresets() {
        #expect(CardSize.step(from: 1.0, larger: true) == 1.2)
        #expect(CardSize.step(from: 1.0, larger: false) == 0.7)
    }

    @Test("Stepping from an in-between slider value lands on the next preset")
    func stepFromSliderValue() {
        #expect(CardSize.step(from: 0.9, larger: true) == 1.0)
        #expect(CardSize.step(from: 0.9, larger: false) == 0.7)
    }

    @Test("Stepping past either end returns nil")
    func stepAtEnds() {
        #expect(CardSize.step(from: 1.5, larger: true) == nil)
        #expect(CardSize.step(from: 0.7, larger: false) == nil)
        #expect(CardSize.step(from: 1.6, larger: true) == nil)  // slider max
        #expect(CardSize.step(from: 0.6, larger: false) == nil) // slider min
    }
}

// MARK: - Placement (lazy columns)

@Suite("MasonryLayout.place")
struct MasonryPlacementTests {

    @Test("Each item goes into the shortest column, like the classic masonry")
    func shortestColumnPlacement() {
        let layout = MasonryLayout(columns: 3, spacing: 10)
        // 300 tall goes left; the next two fill the empty columns; the 4th goes under the
        // shorter of those (column 2, height 100), not under the tall one.
        let placement = layout.place(heights: [300, 200, 100, 50], itemWidth: 100)
        #expect(placement.columns == [[0], [1], [2, 3]])
        #expect(placement.frames[3] == CGRect(x: 220, y: 110, width: 100, height: 50))
    }

    @Test("Every item is placed exactly once, in order within its column")
    func everyItemOnce() {
        let heights = (0..<1_000).map { CGFloat(50 + ($0 * 37) % 400) }
        let placement = MasonryLayout(columns: 4, spacing: 12).place(heights: heights, itemWidth: 200)
        let all = placement.columns.flatMap { $0 }
        #expect(all.sorted() == Array(0..<1_000))
        #expect(placement.columns.allSatisfy { $0 == $0.sorted() })
        #expect(placement.frames.count == 1_000)
    }

    @Test("Columns end up balanced on a large library")
    func balanced() {
        let heights = (0..<3_000).map { CGFloat(80 + ($0 * 53) % 500) }
        let placement = MasonryLayout(columns: 5, spacing: 12).place(heights: heights, itemWidth: 200)
        let bottoms = placement.columns.map { column in column.map { placement.frames[$0].maxY }.max() ?? 0 }
        #expect((bottoms.max() ?? 0) - (bottoms.min() ?? 0) <= 580 + 12)   // within one tallest card + gap
    }

    @Test("Placing 5,000 cards is fast")
    func fast() {
        let heights = (0..<5_000).map { CGFloat(80 + ($0 * 53) % 500) }
        let start = ContinuousClock.now
        _ = MasonryLayout(columns: 5, spacing: 12).place(heights: heights, itemWidth: 200)
        #expect(ContinuousClock.now - start < .milliseconds(100))
    }
}

@Suite("MasonryEstimate.cardHeight")
struct MasonryEstimateTests {

    @Test("A portrait image makes a taller card than a landscape one")
    func aspectMatters() {
        let portrait = MasonryEstimate.cardHeight(width: 200, imageAspect: 0.5, hasImage: true,
                                                  title: nil, titleSize: 14, note: nil, noteSize: 12, showsDate: false)
        let landscape = MasonryEstimate.cardHeight(width: 200, imageAspect: 2, hasImage: true,
                                                   title: nil, titleSize: 14, note: nil, noteSize: 12, showsDate: false)
        #expect(portrait == 400)
        #expect(landscape == 100)
    }

    @Test("Images are capped at 500 pt, like the card; no image = 100 pt placeholder")
    func capsAndPlaceholder() {
        #expect(MasonryEstimate.cardHeight(width: 300, imageAspect: 0.1, hasImage: true,
                                           title: nil, titleSize: 14, note: nil, noteSize: 12, showsDate: false) == 500)
        #expect(MasonryEstimate.cardHeight(width: 300, imageAspect: nil, hasImage: false,
                                           title: nil, titleSize: 14, note: nil, noteSize: 12, showsDate: false) == 100)
    }

    @Test("The folder line adds one 10 pt line, like the date")
    func folderLine() {
        func height(date: Bool, folder: Bool) -> CGFloat {
            MasonryEstimate.cardHeight(width: 200, imageAspect: 2, hasImage: true, title: "T", titleSize: 12,
                                       note: nil, noteSize: 14, showsDate: date, showsFolder: folder)
        }
        // One 13 pt line plus one 5 pt stack spacing.
        #expect(abs(height(date: false, folder: true) - height(date: false, folder: false) - 18) < 0.01)
        #expect(abs(height(date: true, folder: true) - height(date: true, folder: false) - 18) < 0.01)
    }

    @Test("Text adds height but stops at the card's line limits")
    func textLimits() {
        let short = MasonryEstimate.textHeight("Hello", width: 200, fontSize: 12, maxLines: 5)
        let long = MasonryEstimate.textHeight(String(repeating: "word ", count: 500), width: 200, fontSize: 12, maxLines: 5)
        let paragraphs = MasonryEstimate.textHeight("a\nb\nc", width: 200, fontSize: 12, maxLines: 5)
        #expect(short == 15)
        #expect(long == 75)          // 5 lines × 12 × 1.25
        #expect(paragraphs == 45)    // each line break starts a new line
    }

    /// textHeight stops counting early for speed; it must still match wrapping every paragraph.
    @Test("Early-stopping text estimate matches the full count")
    func matchesFullCount() {
        func reference(_ text: String, width: CGFloat, fontSize: Double, maxLines: Int) -> CGFloat {
            let charsPerLine = max(1, Int(width / (fontSize * 0.52)))
            let wrapped = text.split(separator: "\n", omittingEmptySubsequences: false)
                .reduce(0) { $0 + max(1, ($1.count + charsPerLine - 1) / charsPerLine) }
            return CGFloat(min(maxLines, wrapped)) * fontSize * 1.25
        }
        var generator = SystemRandomNumberGenerator()
        let pieces = ["a", "word ", "é", "👍🏽", "\n", "\n\n", "\r\n", String(repeating: "x", count: 90)]
        for _ in 0..<2_000 {
            let text = (0..<Int.random(in: 0...60, using: &generator))
                .map { _ in pieces.randomElement(using: &generator) ?? "" }.joined()
            for width in [1.0, 40, 180, 600] {
                for maxLines in [1, 2, 5] {
                    #expect(MasonryEstimate.textHeight(text, width: width, fontSize: 12, maxLines: maxLines)
                            == reference(text, width: width, fontSize: 12, maxLines: maxLines),
                            "\(text.debugDescription) width \(width) maxLines \(maxLines)")
                }
            }
        }
    }
}

import Foundation
import SwiftData

/// Tidy Up (1.6): duplicates and broken links. Duplicates are found offline from the saved URLs;
/// links are only checked when the user asks.
nonisolated enum TidyUp {

    // MARK: - Duplicates

    /// Query parameters that only track where a click came from — never part of what the page is.
    static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "ref", "ref_src",
        "ref_url", "_hsenc", "_hsmi", "yclid", "si",
    ]

    /// Two links are the same item when these match: shop products by product ID (the same
    /// matching as shop import), everything else by the URL without scheme, `www.`, trailing
    /// slash, `#fragment` and tracking parameters. Paths keep their case (some sites care).
    static func duplicateKey(for urlString: String) -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let product = ShopImport.productKey(for: trimmed)
        if product != trimmed { return product }
        guard var parts = URLComponents(string: trimmed), let host = parts.host?.lowercased() else {
            return trimmed.lowercased()
        }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        parts.queryItems = parts.queryItems?.filter { item in
            let name = item.name.lowercased()
            return !name.hasPrefix("utm_") && !trackingParameters.contains(name)
        }
        let query = (parts.percentEncodedQuery ?? "").isEmpty ? "" : "?" + (parts.percentEncodedQuery ?? "")
        let port = parts.port.map { ":\($0)" } ?? ""
        return site + port + path + query
    }

    struct Entry {
        let id: UUID
        let url: String
        let dateAdded: Date
    }

    /// Groups of items saved more than once, each oldest first (the one preselected to keep);
    /// groups ordered by their oldest item.
    static func duplicateGroups(_ entries: [Entry]) -> [[UUID]] {
        let byKey: [String: [Entry]] = Dictionary(grouping: entries) { duplicateKey(for: $0.url) }
        let groups: [[Entry]] = byKey.values
            .filter { $0.count > 1 }
            .map { group in group.sorted { $0.dateAdded < $1.dateAdded } }
        return groups
            .sorted { $0[0].dateAdded < $1[0].dateAdded }
            .map { group in group.map(\.id) }
    }

    // MARK: - Broken links

    enum Verdict: Equatable {
        case fine
        /// Clearly gone: 404 / 410, or the site's name doesn't exist any more.
        case gone
        /// Didn't answer clearly (blocked, rate-limited, slow, server error) — never flagged.
        case unsure
    }

    static func verdict(status: Int?, error: URLError.Code?) -> Verdict {
        if let error {
            return [.cannotFindHost, .dnsLookupFailed].contains(error) ? .gone : .unsure
        }
        switch status ?? 0 {
        case 200..<400: return .fine
        case 404, 410:  return .gone
        default:        return .unsure
        }
    }

    /// HEAD first (cheap); some servers don't answer HEAD properly, so anything but a clear
    /// "fine" is asked again with GET, and the GET answer decides.
    static func check(_ url: URL, session: URLSession) async -> Verdict {
        let head = await ask(url, method: "HEAD", session: session)
        if head == .fine || Task.isCancelled { return head }
        return await ask(url, method: "GET", session: session)
    }

    private static func ask(_ url: URL, method: String, session: URLSession) async -> Verdict {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = method
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        do {
            // bytes(for:) returns once the headers arrive, so a GET doesn't download the page.
            let (_, response) = try await session.bytes(for: request)
            return verdict(status: (response as? HTTPURLResponse)?.statusCode, error: nil)
        } catch let error as URLError {
            return verdict(status: nil, error: error.code)
        } catch {
            return .unsure
        }
    }

    /// Checks every link, at most `maxConcurrent` at a time (polite to sites, light on the Mac).
    /// `progress` gets the number checked so far. Stops early when the task is cancelled.
    static func checkAll(_ links: [(id: UUID, url: URL)], session: URLSession, maxConcurrent: Int = 4,
                         progress: @escaping @Sendable (Int) async -> Void) async -> [UUID: Verdict] {
        var results: [UUID: Verdict] = [:]
        await withTaskGroup(of: (UUID, Verdict).self) { group in
            var pending = links.makeIterator()
            func addNext() -> Bool {
                guard !Task.isCancelled, let next = pending.next() else { return false }
                group.addTask { (next.id, await check(next.url, session: session)) }
                return true
            }
            for _ in 0..<maxConcurrent { if !addNext() { break } }
            for await (id, verdict) in group {
                results[id] = verdict
                await progress(results.count)
                _ = addNext()
            }
        }
        return results
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 20
        configuration.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: configuration)
    }
}

// MARK: - Merging

@MainActor
extension TidyUp {
    /// Folds `others` into `keep` and deletes them, keeping the best of each: every tag, every
    /// note (combined), the earliest date added, the latest open, a folder if `keep` has none,
    /// favorite/read if any copy was. Archived only if every copy was. Saved at once so ⌘Z
    /// brings the copies back.
    static func merge(keep: Bookmark, others: [Bookmark], context: ModelContext) {
        let all = [keep] + others
        for tag in others.flatMap(\.tags) where !keep.tags.contains(where: { $0.id == tag.id }) {
            keep.tags.append(tag)
        }
        let notes = all.compactMap { $0.note?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var uniqueNotes: [String] = []
        for note in notes where !uniqueNotes.contains(note) { uniqueNotes.append(note) }
        if uniqueNotes.count > 1 {
            keep.note = uniqueNotes.joined(separator: "\n\n")
            keep.noteFormatted = nil   // formatting can't be stitched together; the text is kept
        } else if keep.note?.isEmpty ?? true, let only = uniqueNotes.first {
            let source = all.first { $0.note?.trimmingCharacters(in: .whitespacesAndNewlines) == only }
            keep.note = source?.note
            keep.noteFormatted = source?.noteFormatted
        }
        keep.dateAdded = all.map(\.dateAdded).min() ?? keep.dateAdded
        keep.lastOpenedDate = all.compactMap(\.lastOpenedDate).max()
        keep.rediscoverKeptDate = all.compactMap(\.rediscoverKeptDate).max()
        keep.isRead = all.contains(where: \.isRead)
        keep.isPinned = all.contains(where: \.isPinned)
        keep.archivedDate = all.allSatisfy(\.isArchived) ? keep.archivedDate : nil
        if keep.collection == nil { keep.collection = others.first { $0.collection != nil }?.collection }
        if keep.selectedImageURL == nil { keep.selectedImageURL = others.first { $0.selectedImageURL != nil }?.selectedImageURL }
        for image in others.flatMap(\.imageURLs) where !keep.imageURLs.contains(image) { keep.imageURLs.append(image) }
        if keep.price == nil { keep.price = others.first { $0.price != nil }?.price }
        if keep.pageDescription == nil { keep.pageDescription = others.first { $0.pageDescription != nil }?.pageDescription }
        others.forEach { context.delete($0) }
        try? context.save()
    }
}

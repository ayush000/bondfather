import Foundation
import os

/// Gemini results keyed by offering ID, so each issuer is looked up once unless refreshed.
struct EnrichmentCache {
    private static let key = "com.bondfather.enrichmentCache.v1"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> [String: OfferingEnrichment] {
        guard let data = defaults.data(forKey: Self.key) else { return [:] }
        do {
            return try JSONDecoder().decode([String: OfferingEnrichment].self, from: data)
        } catch {
            Logger.gemini.error(
                "Discarding unreadable enrichment cache: \(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }

    /// Adds the entries to the saved cache, replacing any with the same IDs, and returns the result.
    ///
    /// Reads the saved cache again rather than merging into a copy the caller read before a slow Gemini call, so it
    /// keeps entries that another refresh saved in the meantime.
    @discardableResult
    func merge(_ entries: [String: OfferingEnrichment]) -> [String: OfferingEnrichment] {
        var cache = load()
        guard !entries.isEmpty else { return cache }
        cache.merge(entries) { _, new in new }
        save(cache)
        return cache
    }

    func save(_ cache: [String: OfferingEnrichment]) {
        do {
            defaults.set(try JSONEncoder().encode(cache), forKey: Self.key)
        } catch {
            Logger.gemini.error("Couldn't save enrichment cache: \(error.localizedDescription, privacy: .public)")
        }
    }
}

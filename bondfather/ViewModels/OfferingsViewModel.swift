import Foundation
import os

enum LoadState {
    case loading
    case loaded([Offering])
    case failed(message: String)
}

@Observable
final class OfferingsViewModel {
    /// How long a loaded list counts as current. Returning to the app after that reloads it.
    static let maxAge: TimeInterval = 60 * 60

    private(set) var loadState: LoadState
    /// When the list was last loaded successfully.
    private var lastLoaded: Date?
    private var loadTask: Task<Void, Never>?
    private let service = OfferingService()

    init(loadState: LoadState = .loading) {
        self.loadState = loadState
    }

    /// Loads the list, replacing any load that is still running.
    ///
    /// The work runs in a task of its own, so it finishes even when SwiftUI cancels the pull-to-refresh that started
    /// it. SwiftUI does that when the refreshed view is replaced, as when the error screen gives way to the spinner.
    func load() async {
        loadTask?.cancel()
        let task = Task { await performLoad() }
        loadTask = task
        await task.value
        if loadTask == task { loadTask = nil }
    }

    /// Reloads the list unless it is current or a load is already running.
    func refreshIfStale(now: Date = .now) async {
        guard loadTask == nil, Self.isStale(lastLoaded: lastLoaded, now: now) else { return }
        await load()
    }

    /// Stops a running load. Left running, it would be suspended with the app mid-request and fail, or come back with
    /// details and insights missing, when the app returns.
    func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
    }

    /// Puts regenerated issuer insights into the list, so reopening the offering shows them.
    func updateEnrichment(_ enrichment: OfferingEnrichment, forOfferingWithId id: Offering.ID) {
        guard case .loaded(var offerings) = loadState else { return }
        for index in offerings.indices where offerings[index].id == id {
            offerings[index].enrichment = enrichment
        }
        loadState = .loaded(offerings)
    }

    static func isStale(lastLoaded: Date?, now: Date) -> Bool {
        guard let lastLoaded else { return true }
        // A clock that was set back can put the last load in the future. Treat that as stale too.
        return !(0..<maxAge).contains(now.timeIntervalSince(lastLoaded))
    }

    private func performLoad() async {
        // Keep showing the current list while a refresh is in flight.
        if case .loaded = loadState {} else { loadState = .loading }
        do {
            let offerings = try await service.fetchOfferings()
            // A cancelled load can still return, with the announcement details or insights it couldn't fetch missing.
            try Task.checkCancellation()
            loadState = .loaded(
                offerings.sorted {
                    ($0.subscriptionStart ?? .distantFuture) < ($1.subscriptionStart ?? .distantFuture)
                })
            lastLoaded = .now
        } catch {
            // A newer load replaced this one, or the app went to the background. Leave the current state as is.
            // URLSession reports cancellation as URLError.cancelled, not CancellationError, so check the task instead.
            guard !Task.isCancelled else { return }
            Logger.offerings.error("Loading offerings failed: \(error.localizedDescription, privacy: .public)")
            // A failed refresh, for example right after the phone wakes and before it's back online, keeps the list
            // on screen. It stays stale, so the next return to the app tries again.
            if case .loaded = loadState {} else { loadState = .failed(message: error.localizedDescription) }
        }
    }
}

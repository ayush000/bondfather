import Foundation
import Testing

@testable import bondfather

@MainActor
struct OfferingsViewModelTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func treatsNeverLoadedListAsStale() {
        #expect(OfferingsViewModel.isStale(lastLoaded: nil, now: now))
    }

    @Test(
        arguments: [
            (0, false),
            (30 * 60, false),
            (60 * 60, true),
            (20 * 60 * 60, true),
            // The clock was set back after the last load.
            (-60, true),
        ] as [(TimeInterval, Bool)])
    func treatsListOlderThanAnHourAsStale(secondsAgo: TimeInterval, stale: Bool) {
        #expect(OfferingsViewModel.isStale(lastLoaded: now.addingTimeInterval(-secondsAgo), now: now) == stale)
    }

    @Test func updatesEnrichmentOfMatchingOfferings() throws {
        let missing = Offering(ticker: "A", issuerName: "A", subscriptionStart: nil, subscriptionEnd: nil, markets: [])
        let other = Offering(ticker: "B", issuerName: "B", subscriptionStart: nil, subscriptionEnd: nil, markets: [])
        let enrichment = try #require(Offering.preview.enrichment)
        let viewModel = OfferingsViewModel(loadState: .loaded([missing, other]))

        viewModel.updateEnrichment(enrichment, forOfferingWithId: "A")

        guard case .loaded(let offerings) = viewModel.loadState else {
            Issue.record("Expected a loaded list, got \(viewModel.loadState)")
            return
        }
        #expect(offerings.map(\.id) == ["A", "B"])
        #expect(offerings[0].enrichment == enrichment)
        #expect(offerings[1].enrichment == nil)
    }

    @Test func ignoresEnrichmentWhileNothingIsLoaded() throws {
        let viewModel = OfferingsViewModel()
        viewModel.updateEnrichment(try #require(Offering.preview.enrichment), forOfferingWithId: "A")
        guard case .loading = viewModel.loadState else {
            Issue.record("Expected the loading state to stay, got \(viewModel.loadState)")
            return
        }
    }
}

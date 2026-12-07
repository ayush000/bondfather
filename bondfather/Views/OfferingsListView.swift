import SwiftUI

struct OfferingsListView: View {
    @State private var viewModel = OfferingsViewModel()
    @State private var showingSettings = false
    @AppStorage("hasSeenSettingsPrompt") private var hasSeenSettingsPrompt = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            content
                .refreshable { await viewModel.load() }
                .navigationTitle("Estonian IPOs")
                .navigationDestination(for: Offering.self) { offering in
                    OfferingDetailView(offering: offering) { enrichment in
                        viewModel.updateEnrichment(enrichment, forOfferingWithId: offering.id)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape") {
                            showingSettings = true
                        }
                    }
                }
                .sheet(isPresented: $showingSettings) {
                    SettingsView(onSave: {
                        Task { await viewModel.load() }
                    })
                }
        }
        // Load while the app is in the foreground, and again on each return once the list is an hour old. The daily
        // background check doesn't update this list. iOS can also launch the app in the background for that check,
        // and a load started then would be suspended mid-request, so loads wait for the foreground and stop when the
        // app leaves it.
        .task(id: scenePhase) {
            switch scenePhase {
            case .active:
                await viewModel.refreshIfStale()
                if !hasSeenSettingsPrompt, Secrets.geminiAPIKey == nil {
                    hasSeenSettingsPrompt = true
                    showingSettings = true
                }
            case .background:
                viewModel.cancelLoad()
            default:
                break
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.loadState {
        case .loading:
            ProgressView()
        case .loaded(let offerings) where offerings.isEmpty:
            List {
                ContentUnavailableView(
                    "No Upcoming Offerings",
                    systemImage: "chart.line.uptrend.xyaxis",
                    description: Text("No Estonian public offerings found for the next year.")
                )
            }
        case .loaded(let offerings):
            List(offerings) { offering in
                NavigationLink(value: offering) {
                    OfferingRow(offering: offering)
                }
            }
        case .failed(let message):
            List {
                ContentUnavailableView(
                    "Could Not Load Offerings",
                    systemImage: "exclamationmark.triangle",
                    description: Text("\(message)\nPull to refresh.")
                )
            }
        }
    }
}

#Preview {
    OfferingsListView()
}

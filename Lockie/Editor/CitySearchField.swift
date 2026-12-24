import SwiftUI

/// Type a city and pick from the results. No location permission is asked.
struct CitySearchField: View {
    let weather: any WeatherServicing
    @Binding var location: WeatherLocation?

    @State private var query = ""
    @State private var results: [WeatherLocation] = []
    @State private var state = SearchState.idle

    private enum SearchState: Equatable {
        case idle
        case searching
        case noResults
        case failed
    }

    var body: some View {
        if let location {
            LabeledContent("City") {
                HStack {
                    Text(location.displayName)
                        .lineLimit(1)
                    Button("Change") {
                        self.location = nil
                        query = ""
                    }
                    .buttonStyle(.link)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                TextField("City", text: $query, prompt: Text("Search for a city"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search(immediately: true) } }

                switch state {
                case .idle:
                    EmptyView()
                case .searching:
                    ProgressView().controlSize(.small)
                case .noResults:
                    Text("No cities found.").font(.callout).foregroundStyle(.secondary)
                case .failed:
                    Text("Could not search. Check your connection and try again.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                ForEach(results) { result in
                    Button {
                        location = result
                        results = []
                        state = .idle
                    } label: {
                        Label(result.displayName, systemImage: "mappin.and.ellipse")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .task(id: query) { await search(immediately: false) }
        }
    }

    private func search(immediately: Bool) async {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            results = []
            state = .idle
            return
        }
        if !immediately {
            // Wait for typing to pause.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
        }
        state = .searching
        let found = await weather.search(trimmed)
        guard !Task.isCancelled || immediately else { return }
        switch found {
        case nil:
            results = []
            state = .failed
        case let found? where found.isEmpty:
            results = []
            state = .noResults
        case let found?:
            results = found
            state = .idle
        }
    }
}

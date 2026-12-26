import Foundation

/// Opens a given screen with sample progress on the demo server, for screenshots and quick checks.
/// Launch with `-CliffzyScreen <name>` (Xcode scheme argument or `simctl launch`).
/// Names: feed, series, locked, episodes, paywall, discover, mylist, profile.
/// Add `-CliffzyServer live` to open the screen with the real catalog instead of the demo server.
enum DemoScreen: String, CaseIterable {
    case feed, series, locked, episodes, paywall, discover, mylist, profile

    static var requested: DemoScreen? {
        UserDefaults.standard.string(forKey: "CliffzyScreen").flatMap(DemoScreen.init(rawValue:))
    }
}

extension AppModel {
    /// Seeds sample history on the demo server and routes to the requested screen.
    func applyDemoScreen(_ screen: DemoScreen) async {
        guard let first = allSeries.first else { return }
        if api is DemoAPI {
            for (index, series) in allSeries.prefix(4).enumerated().reversed() {
                try? await api.reportProgress(seriesID: series.id, episode: [4, 12, 2, 7][index], positionSec: 30)
                try? await api.save(seriesID: series.id)
            }
            await library.refresh()
        }
        guard let detailed = try? await detailedSeries(first) else { return }
        let locked = detailed.episodes.first { !access(for: $0).isPlayable }?.number ?? detailed.episodeCount

        switch screen {
        case .feed:
            selectedTab = .forYou
        case .discover:
            selectedTab = .discover
        case .mylist:
            selectedTab = .myList
        case .profile:
            selectedTab = .profile
        case .series:
            presentedSeries = SeriesSelection(series: detailed, episode: 2)
        case .locked:
            presentedSeries = SeriesSelection(series: detailed, episode: locked)
        case .episodes:
            presentedSeries = SeriesSelection(series: detailed, episode: 2, showsEpisodes: true)
        case .paywall:
            selectedTab = .profile
            paywallPresented = true
        }
    }
}

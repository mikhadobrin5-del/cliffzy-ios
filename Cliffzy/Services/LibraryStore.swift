import Foundation
import Observation

/// My List and watch history, kept on the server so they follow the account.
/// Changes show at once and are sent in the background; likes and finished series stay on the device.
@MainActor
@Observable
final class LibraryStore {
    private(set) var favoriteSeriesIDs: [String] = []
    /// Series ID → last episode reached; `recentSeriesIDs` is most recent first.
    private(set) var lastEpisode: [String: Int] = [:]
    private(set) var recentSeriesIDs: [String] = []
    private(set) var likedSeriesIDs: Set<String>
    /// Series watched to the end: they start over from episode 1 and leave Continue watching.
    private(set) var finishedSeriesIDs: Set<String>

    /// Series ID → second inside `lastEpisode`. Not observed: it changes while a video plays.
    @ObservationIgnored private var lastPosition: [String: Int] = [:]
    @ObservationIgnored private let api: any CliffzyAPI
    @ObservationIgnored private let defaults: UserDefaults
    /// Progress waiting to be sent, one entry per series, oldest first.
    @ObservationIgnored private var unsent: [(seriesID: String, episode: Int, position: Int)] = []
    @ObservationIgnored private var sending: Task<Void, Never>?

    private enum Key {
        static let liked = "library.liked"
        static let finished = "library.finished"
    }

    init(api: any CliffzyAPI, defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
        likedSeriesIDs = Set(defaults.stringArray(forKey: Key.liked) ?? [])
        finishedSeriesIDs = Set(defaults.stringArray(forKey: Key.finished) ?? [])
    }

    /// Reloads My List and history from the server.
    func refresh() async {
        await flush()
        async let list = api.myList()
        async let history = api.history()
        if let list = try? await list {
            favoriteSeriesIDs = list.map(\.id)
        }
        if let history = try? await history {
            recentSeriesIDs = history.map(\.series.id)
            lastEpisode = Dictionary(history.map { ($0.series.id, $0.episode) }, uniquingKeysWith: { first, _ in first })
            lastPosition = Dictionary(history.map { ($0.series.id, $0.positionSec) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// "Continue watching" from the home feed, so it shows before the history request returns.
    func apply(continueWatching items: [ContinueItem]) {
        for item in items.reversed() where !recentSeriesIDs.contains(item.series.id) {
            recentSeriesIDs.insert(item.series.id, at: 0)
            lastEpisode[item.series.id] = item.episode
            lastPosition[item.series.id] = item.positionSec
        }
    }

    // MARK: Likes and My List

    func isLiked(_ seriesID: String) -> Bool {
        likedSeriesIDs.contains(seriesID)
    }

    func toggleLike(_ seriesID: String) {
        if likedSeriesIDs.contains(seriesID) {
            likedSeriesIDs.remove(seriesID)
        } else {
            likedSeriesIDs.insert(seriesID)
        }
        defaults.set(Array(likedSeriesIDs), forKey: Key.liked)
    }

    func isFavorite(_ seriesID: String) -> Bool {
        favoriteSeriesIDs.contains(seriesID)
    }

    func toggleFavorite(_ seriesID: String) {
        let adding = !isFavorite(seriesID)
        if adding {
            favoriteSeriesIDs.insert(seriesID, at: 0)
        } else {
            favoriteSeriesIDs.removeAll { $0 == seriesID }
        }
        let api = api
        Task {
            do {
                if adding { try await api.save(seriesID: seriesID) } else { try await api.unsave(seriesID: seriesID) }
            } catch {
                // Put it back as the server has it.
                if adding { favoriteSeriesIDs.removeAll { $0 == seriesID } } else if !isFavorite(seriesID) { favoriteSeriesIDs.insert(seriesID, at: 0) }
            }
        }
    }

    // MARK: Progress

    /// Started and not watched to the end, most recent first.
    var continueSeriesIDs: [String] {
        recentSeriesIDs.filter { !finishedSeriesIDs.contains($0) }
    }

    /// The episode to open: the last one watched, or 1 for a new or finished series.
    func resumeEpisode(for seriesID: String) -> Int {
        finishedSeriesIDs.contains(seriesID) ? 1 : lastEpisode[seriesID] ?? 1
    }

    /// Second to start from when this episode is the one the viewer left.
    func resumePosition(for seriesID: String, episode: Int) -> Int {
        guard !finishedSeriesIDs.contains(seriesID), lastEpisode[seriesID] == episode else { return 0 }
        return lastPosition[seriesID] ?? 0
    }

    /// Where the viewer is: shown at once, saved on the server for Continue watching.
    func recordWatched(seriesID: String, episodeNumber: Int, positionSec: Int = 0) {
        // Starting over makes a finished series unfinished; going back to its last episode does not.
        if finishedSeriesIDs.contains(seriesID), lastEpisode[seriesID] != episodeNumber { setFinished(seriesID, false) }
        if lastEpisode[seriesID] != episodeNumber { lastEpisode[seriesID] = episodeNumber }
        if recentSeriesIDs.first != seriesID {
            recentSeriesIDs.removeAll { $0 == seriesID }
            recentSeriesIDs.insert(seriesID, at: 0)
        }
        lastPosition[seriesID] = positionSec
        // One request at a time, in order: a late answer must not put the viewer back an episode.
        unsent.removeAll { $0.seriesID == seriesID }
        unsent.append((seriesID, episodeNumber, positionSec))
        send()
    }

    /// The last episode was watched to the end.
    func markFinished(_ seriesID: String) {
        guard !finishedSeriesIDs.contains(seriesID) else { return }
        setFinished(seriesID, true)
    }

    /// Waits until the progress so far has been sent (before the app goes to the background).
    func flush() async {
        await sending?.value
    }

    private func send() {
        guard sending == nil else { return }
        sending = Task {
            while !unsent.isEmpty {
                let next = unsent.removeFirst()
                try? await api.reportProgress(seriesID: next.seriesID, episode: next.episode, positionSec: next.position)
            }
            sending = nil
        }
    }

    private func setFinished(_ seriesID: String, _ finished: Bool) {
        if finished { finishedSeriesIDs.insert(seriesID) } else { finishedSeriesIDs.remove(seriesID) }
        defaults.set(Array(finishedSeriesIDs), forKey: Key.finished)
    }

    /// After the account is deleted.
    func clear() {
        unsent.removeAll()
        favoriteSeriesIDs = []
        lastEpisode = [:]
        lastPosition = [:]
        recentSeriesIDs = []
        likedSeriesIDs = []
        finishedSeriesIDs = []
        defaults.removeObject(forKey: Key.liked)
        defaults.removeObject(forKey: Key.finished)
    }
}

import Foundation
import Observation
import StoreKit
import UIKit

enum AppTab: Hashable {
    case forYou, discover, myList, profile
}

/// Shared services and app-wide UI state, injected once at the root.
@MainActor
@Observable
final class AppModel {
    let api: any CliffzyAPI
    let account: AccountStore
    let purchases: PurchaseService
    let library: LibraryStore
    @ObservationIgnored let players = PlayerPool()

    var selectedTab: AppTab = .forYou
    /// The VIP paywall opened from outside a series (Profile, the crown in the feed header).
    var paywallPresented = false
    /// The series player: every tab, a shared link and the demo screens open it here.
    var presentedSeries: SeriesSelection?

    /// The catalog, shared by every tab so they show the same series without refetching.
    private(set) var allSeries: [Series] = []
    private(set) var shelves: [Shelf] = []
    private(set) var genres: [String] = []
    private(set) var catalogState: LoadState = .idle
    @ObservationIgnored private var catalogDate = Date.distantPast
    @ObservationIgnored private var accountDate = Date.distantPast
    /// A shared link that arrived before the catalog.
    @ObservationIgnored private var pendingSeriesID: String?
    /// Episodes the server refused to play (402) since the detail loaded: shown locked.
    private(set) var refusedEpisodeIDs: Set<String> = []

    enum LoadState: Equatable {
        case idle, loading, loaded, failed(String)
    }

    init(api: any CliffzyAPI = AppConfig.makeAPI(), account: AccountStore? = nil, defaults: UserDefaults = .standard) {
        let account = account ?? AccountStore(defaults: defaults)
        self.api = api
        self.account = account
        library = LibraryStore(api: api, defaults: defaults)
        purchases = PurchaseService(api: api, account: account, previewStore: api is DemoAPI)
        players.resolver = { [api] episode in
            try await api.playback(seriesID: episode.seriesID, episode: episode.number)
        }
        players.onFailure = { [weak self] episode, error in
            guard let self, (error as? APIError) == .vipRequired else { return }
            self.refusedEpisodeIDs.insert(episode.id)
            // VIP may have just ended: read the account again.
            Task { await self.refreshAccount() }
        }
    }

    // MARK: Startup

    /// Account, catalog, purchases and library in parallel.
    func start() async {
        async let catalog: Void = loadCatalogIfNeeded()
        async let products: Void = purchases.loadProducts()
        await refreshAccount()
        _ = await (catalog, products)
        await purchases.syncWithServer()
        await library.refresh()
    }

    func refreshAccount() async {
        guard let me = try? await api.me() else { return }
        account.apply(me)
        accountDate = Date()
    }

    /// Back from the background: catch up with what changed on the server meanwhile.
    func becameActive() async {
        if catalogState == .idle || catalogState == .loading { return }
        if allSeries.isEmpty {
            await retry()
            return
        }
        if -accountDate.timeIntervalSinceNow > 5 * 60 { await refreshAccount() }
        if -catalogDate.timeIntervalSinceNow > 30 * 60 { await reloadCatalog() }
        if purchases.plans.isEmpty { await purchases.loadProducts() }
    }

    /// Before the app is suspended: the last position must reach the server.
    func movedToBackground() {
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard task != .invalid else { return }
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask { end() }
        Task {
            await library.flush()
            end()
        }
    }

    /// "Try again" after the first load failed: everything `start()` could not get.
    func retry() async {
        await reloadCatalog()
        guard !allSeries.isEmpty else { return }
        await refreshAccount()
        await library.refresh()
        if purchases.plans.isEmpty { await purchases.loadProducts() }
    }

    func loadCatalogIfNeeded() async {
        guard catalogState == .idle else { return }
        await reloadCatalog()
    }

    func reloadCatalog() async {
        // A refresh keeps the current catalog on screen.
        if allSeries.isEmpty { catalogState = .loading }
        do {
            let feed = try await api.home()
            let previous = Dictionary(allSeries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            allSeries = feed.all.enumerated().map { index, card in
                let fresh = Series(card: card, paletteIndex: index)
                // Keep episodes already loaded for a series whose episode count did not change.
                if let old = previous[card.id], old.hasEpisodes, old.episodeCount == card.episodeCount {
                    var kept = old
                    kept.posterURL = card.posterUrl ?? old.posterURL
                    return kept
                }
                return fresh
            }
            let byID = Dictionary(allSeries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            shelves = feed.shelves.compactMap { row in
                let items = row.items.compactMap { byID[$0.id] }
                guard !items.isEmpty else { return nil }
                return Shelf(id: row.id, title: row.title, series: items)
            }
            genres = feed.genres
            library.apply(continueWatching: feed.continueWatching)
            catalogState = .loaded
            let firstLoad = catalogDate == .distantPast
            catalogDate = Date()
            if firstLoad, let screen = DemoScreen.requested { await applyDemoScreen(screen) }
            if let id = pendingSeriesID { openSeries(id: id) }
        } catch {
            catalogState = allSeries.isEmpty ? .failed(error.viewerMessage) : .loaded
        }
    }

    // MARK: Opening a series

    /// Opens the player where the viewer left the series, or at the given episode.
    func open(_ series: Series, episode: Int? = nil) {
        guard series.episodeCount > 0 else { return }
        presentedSeries = SeriesSelection(series: series, episode: episode ?? resumeEpisode(for: series))
    }

    /// A shared link: https://cliffzy-api.onrender.com/s/<series> or cliffzy://s/<series>.
    func open(_ url: URL) {
        guard let id = AppConfig.seriesID(from: url) else { return }
        openSeries(id: id)
    }

    private func openSeries(id: String) {
        guard !allSeries.isEmpty else {
            pendingSeriesID = id
            return
        }
        pendingSeriesID = nil
        guard let series = series(id: id), presentedSeries?.series.id != id else { return }
        guard paywallPresented else { return open(series) }
        // One sheet at a time: the paywall has to be gone before the player can open.
        paywallPresented = false
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            open(series)
        }
    }

    // MARK: Series

    func series(id: String) -> Series? {
        allSeries.first { $0.id == id }
    }

    /// The series with its episode list and access rules, from the cache or the server.
    func detailedSeries(_ series: Series, refresh: Bool = false) async throws -> Series {
        if !refresh, let cached = self.series(id: series.id), cached.hasEpisodes { return cached }
        let detail = try await api.series(id: series.id)
        let base = self.series(id: series.id) ?? series
        let updated = base.applying(detail)
        if let index = allSeries.firstIndex(where: { $0.id == series.id }) {
            allSeries[index] = updated
        }
        refusedEpisodeIDs.subtract(updated.episodes.map(\.id))
        return updated
    }

    /// Whether an episode plays now: the server's answer, opened by VIP bought since, closed by a 402.
    func access(for episode: Episode) -> EpisodeAccess {
        if refusedEpisodeIDs.contains(episode.id) && !account.isVIP { return .locked }
        return account.access(for: episode)
    }

    /// VIP turned on: episodes the server refused get a fresh link.
    func vipDidChange() {
        guard account.isVIP else { return }
        refusedEpisodeIDs.removeAll()
        players.forgetFailures()
    }

    /// With a small catalog Discover shows each series once instead of repeating it on shelves.
    var isSmallCatalog: Bool { allSeries.count < 10 }

    /// What to offer after the last episode: the next series in the catalog, not yet started if possible.
    func nextSeries(after id: String) -> Series? {
        guard let index = allSeries.firstIndex(where: { $0.id == id }), allSeries.count > 1 else { return nil }
        let rotation = allSeries[(index + 1)...] + allSeries[..<index]
        return rotation.first { library.lastEpisode[$0.id] == nil } ?? rotation.first
    }

    /// Where to resume a series: the last watched episode, or 1.
    func resumeEpisode(for series: Series) -> Int {
        min(library.resumeEpisode(for: series.id), max(series.episodeCount, 1))
    }

    /// The feed's big button for a series.
    func watchTitle(for series: Series) -> String {
        if library.finishedSeriesIDs.contains(series.id) { return "Watch again" }
        let episode = resumeEpisode(for: series)
        if episode > 1 { return "Continue episode \(episode)" }
        return series.episodeCount == 1 ? "Watch the episode" : "Watch all \(series.episodeCount) episodes"
    }

    // MARK: Rating

    /// Changes when it is a good moment to ask for an App Store rating: the viewer has finished a
    /// few episodes and just closed the player. Once per app version; iOS decides whether to show it.
    private(set) var ratingMoment = 0
    @ObservationIgnored private var finishedEpisodes = 0

    func episodeFinished() {
        finishedEpisodes += 1
    }

    func playerClosed(defaults: UserDefaults = .standard) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        guard finishedEpisodes >= 4, defaults.string(forKey: "rating.askedVersion") != version else { return }
        defaults.set(version, forKey: "rating.askedVersion")
        ratingMoment += 1
    }

    // MARK: Account

    /// "Restore purchases"; returns the message to show, or nil when the viewer closed Apple's sign-in.
    func restorePurchases() async -> String? {
        do {
            try await purchases.restore()
            return account.isVIP ? "VIP is on." : "No active VIP was found for this Apple Account."
        } catch StoreKitError.userCancelled {
            return nil
        } catch {
            return error.viewerMessage
        }
    }

    /// "Delete account": the server removes the account, history and My List; a new anonymous
    /// account is made on the next request. The App Store subscription itself is not cancelled.
    func deleteAccount() async throws {
        try await api.deleteAccount()
        account.reset()
        library.clear()
        players.removeAll()
        refusedEpisodeIDs.removeAll()
        await refreshAccount()
    }
}

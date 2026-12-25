import AVFoundation
import XCTest
@testable import Cliffzy

/// Records progress in the order it arrives, answering slowly for chosen episodes.
private actor SlowProgressServer: CliffzyAPI {
    private(set) var progress: [Int] = []
    private var items: [HistoryItem] = []

    func reportProgress(seriesID: String, episode: Int, positionSec: Int) async throws {
        if episode == 1 { try await Task.sleep(for: .milliseconds(300)) }
        progress.append(episode)
    }

    func setHistory(_ items: [HistoryItem]) { self.items = items }
    func history() async throws -> [HistoryItem] { items }
    func myList() async throws -> [SeriesCard] { [] }
    func home() async throws -> HomeFeed { throw APIError.notFound }
    func series(id: String) async throws -> SeriesDetail { throw APIError.notFound }
    func playback(seriesID: String, episode: Int) async throws -> PlaybackLink { throw APIError.notFound }
    func me() async throws -> Me { Me(userId: "u", vip: false, vipUntil: nil, devMode: false) }
    func deleteAccount() async throws {}
    func save(seriesID: String) async throws {}
    func unsave(seriesID: String) async throws {}
    func verifyAppleTransaction(_ jws: String) async throws -> Me { try await me() }
    func accountID() async throws -> UUID { UUID() }
}

@MainActor
final class AppBehaviorTests: XCTestCase {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "test-\(UUID().uuidString)")! }

    func testProgressReachesTheServerInOrder() async {
        let server = SlowProgressServer()
        let library = LibraryStore(api: server, defaults: defaults())
        library.recordWatched(seriesID: "a", episodeNumber: 1, positionSec: 70)
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))
        library.recordWatched(seriesID: "a", episodeNumber: 2)
        await library.flush()
        let sent = await server.progress
        XCTAssertEqual(sent, [1, 2])
    }

    /// The page can come back to the last episode for a moment while it scrolls on to "Up next".
    func testFinishedSeriesStaysFinishedUntilItStartsOver() {
        let library = LibraryStore(api: SlowProgressServer(), defaults: defaults())
        library.recordWatched(seriesID: "a", episodeNumber: 5, positionSec: 0)
        library.markFinished("a")
        library.recordWatched(seriesID: "a", episodeNumber: 5, positionSec: 80)
        library.recordWatched(seriesID: "a", episodeNumber: 5, positionSec: 0)
        XCTAssertTrue(library.finishedSeriesIDs.contains("a"))
        XCTAssertEqual(library.resumeEpisode(for: "a"), 1)

        library.recordWatched(seriesID: "a", episodeNumber: 1)
        XCTAssertFalse(library.finishedSeriesIDs.contains("a"))
        XCTAssertEqual(library.continueSeriesIDs, ["a"])
    }

    func testResumesFromTheSameSecondUntilFinished() async {
        let server = SlowProgressServer()
        let card = SeriesCard(id: "a", title: "A", posterUrl: nil, episodeCount: 5, tags: [])
        await server.setHistory([HistoryItem(series: card, episode: 3, positionSec: 41, progress: 0.6)])
        let store = defaults()
        let library = LibraryStore(api: server, defaults: store)
        await library.refresh()
        XCTAssertEqual(library.resumeEpisode(for: "a"), 3)
        XCTAssertEqual(library.resumePosition(for: "a", episode: 3), 41)
        XCTAssertEqual(library.resumePosition(for: "a", episode: 4), 0)
        XCTAssertEqual(library.continueSeriesIDs, ["a"])

        library.recordWatched(seriesID: "a", episodeNumber: 5, positionSec: 80)
        library.markFinished("a")
        XCTAssertEqual(library.resumeEpisode(for: "a"), 1)
        XCTAssertEqual(library.continueSeriesIDs, [])
        // Remembered after a restart, and gone once the viewer starts again.
        let relaunched = LibraryStore(api: server, defaults: store)
        XCTAssertTrue(relaunched.finishedSeriesIDs.contains("a"))
        relaunched.recordWatched(seriesID: "a", episodeNumber: 1)
        XCTAssertFalse(relaunched.finishedSeriesIDs.contains("a"))
    }

    func testSharedLinks() {
        XCTAssertEqual(AppConfig.seriesID(from: AppConfig.shareURL(for: "drowned-bride")), "drowned-bride")
        XCTAssertEqual(AppConfig.seriesID(from: URL(string: "cliffzy://s/drowned-bride")!), "drowned-bride")
        XCTAssertNil(AppConfig.seriesID(from: URL(string: "https://example.com/s/drowned-bride")!))
        XCTAssertNil(AppConfig.seriesID(from: URL(string: "https://cliffzy-api.onrender.com/ios/terms")!))
    }

    func testLinkThatArrivesBeforeTheCatalogOpensAfterIt() async {
        let model = AppModel(api: DemoAPI(), defaults: defaults())
        model.open(URL(string: "cliffzy://s/demo-3")!)
        XCTAssertNil(model.presentedSeries)
        await model.reloadCatalog()
        XCTAssertEqual(model.presentedSeries?.series.id, "demo-3")
        XCTAssertEqual(model.presentedSeries?.episode, 1)
    }

    /// The feed and the series player share the player of episode 1.
    func testLeavingPageDoesNotPauseThePageThatTookOver() {
        let pool = PlayerPool()
        let episode = Episode(seriesID: "a", number: 1, duration: 10, access: .free)
        let feed = UUID(), series = UUID()
        pool.play(episode, owner: series)
        pool.play(episode, owner: feed)
        pool.pause(episode, owner: series)
        XCTAssertNotEqual(pool.state(of: episode), .paused)
        pool.pause(episode, owner: feed)
        XCTAssertEqual(pool.state(of: episode), .paused)
    }

    func testPoolKeepsThePlayingEpisode() {
        let pool = PlayerPool(capacity: 2)
        let episodes = (1...6).map { Episode(seriesID: "a", number: $0, duration: 10, access: .free) }
        let first = pool.player(for: episodes[0])
        pool.play(episodes[0], owner: UUID())
        episodes.dropFirst().forEach { _ = pool.player(for: $0) }
        XCTAssertTrue(pool.player(for: episodes[0]) === first)
    }

    /// An episode that has just ended is paused; losing its player lost the end of the series.
    func testPoolKeepsTheEpisodeOnScreenWhenItStops() {
        let pool = PlayerPool(capacity: 2)
        let episodes = (1...6).map { Episode(seriesID: "a", number: $0, duration: 10, access: .free) }
        let page = UUID()
        pool.play(episodes[0], owner: page)
        let first = pool.player(for: episodes[0])
        pool.pause(episodes[0], owner: page)
        episodes.dropFirst().forEach { _ = pool.player(for: $0) }
        XCTAssertTrue(pool.player(for: episodes[0]) === first)
        // The next episode takes its place, and the old one may go.
        pool.play(episodes[1], owner: page)
        episodes.dropFirst().forEach { _ = pool.player(for: $0) }
        XCTAssertFalse(pool.player(for: episodes[0]) === first)
    }

    func testLostConnectionIsAPlainSentence() {
        XCTAssertEqual(URLError(.notConnectedToInternet).viewerMessage, "You're offline. Check the connection and try again.")
        XCTAssertFalse(APIError.invalidResponse.viewerMessage.isEmpty)
    }
}

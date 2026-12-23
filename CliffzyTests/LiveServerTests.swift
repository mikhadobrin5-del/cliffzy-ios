import AVFoundation
import UIKit
import XCTest
@testable import Cliffzy

/// The app's own client against the real server: every series opens, has a poster, plays its first
/// episode and refuses a locked one. Skipped unless CLIFFZY_LIVE=1 (CI runs it as a separate step).
/// Signs in as one fixed anonymous device, so runs do not add accounts.
final class LiveServerTests: XCTestCase {
    @MainActor
    func testEverySeriesPlaysFromTheRealServer() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLIFFZY_LIVE"] == "1", "Set CLIFFZY_LIVE=1 to run")
        let url = try XCTUnwrap(AppConfig.apiBaseURL)
        let api = RemoteAPI(baseURL: url, credentials: InMemoryCredentialStore(deviceID: "ci-live-server-check"))

        let feed = try await api.home()
        XCTAssertFalse(feed.all.isEmpty)
        for card in feed.all {
            let detail = try await api.series(id: card.id)
            XCTAssertEqual(detail.episodes.count, card.episodeCount, card.id)

            let posterURL = try XCTUnwrap(card.posterUrl, card.id)
            let (posterData, _) = try await URLSession.shared.data(from: posterURL)
            let poster = try XCTUnwrap(UIImage(data: posterData), card.id)

            let link = try await api.playback(seriesID: card.id, episode: 1)
            let player = AVPlayer(url: link.url)
            player.isMuted = true
            player.play()
            let started = Date()
            while player.currentTime().seconds < 0.5, player.currentItem?.status != .failed, -started.timeIntervalSinceNow < 30 {
                try await Task.sleep(for: .milliseconds(200))
            }
            XCTAssertGreaterThanOrEqual(player.currentTime().seconds, 0.5, "\(card.id): \(String(describing: player.currentItem?.error))")
            let wait = -started.timeIntervalSinceNow
            player.pause()

            var refused = "no locked episode"
            if let locked = detail.episodes.first(where: { $0.access == "LOCKED" }) {
                do {
                    _ = try await api.playback(seriesID: card.id, episode: locked.number)
                    XCTFail("\(card.id): episode \(locked.number) should need VIP")
                } catch {
                    XCTAssertEqual(error as? APIError, .vipRequired, card.id)
                    refused = "episode \(locked.number) needs VIP"
                }
            }
            print("LIVE \(card.id): \(card.episodeCount) episodes, \(detail.freeEpisodes) free, poster \(Int(poster.size.width))x\(Int(poster.size.height)), first half second after \(String(format: "%.1f", wait)) s, \(refused)")
        }
    }
}

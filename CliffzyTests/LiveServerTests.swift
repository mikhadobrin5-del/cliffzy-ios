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
            let file = try await describeFile(link.url, seconds: detail.episodes.first?.durationSec ?? 0)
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
            print("LIVE \(card.id): \(card.episodeCount) episodes, \(detail.freeEpisodes) free, poster \(Int(poster.size.width))x\(Int(poster.size.height)), first half second after \(String(format: "%.1f", wait)) s, \(refused), \(file)")
        }
    }

    /// What decides how fast a video starts: its index ("moov") should come before the picture data,
    /// and the bitrate should fit a phone connection.
    private func describeFile(_ url: URL, seconds: Int) async throws -> String {
        var request = URLRequest(url: url)
        request.setValue("bytes=0-65535", forHTTPHeaderField: "Range")
        let asked = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        let answer = Int(-asked.timeIntervalSinceNow * 1000)
        let range = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Range") ?? ""
        let bytes = range.split(separator: "/").last.flatMap { Double($0) } ?? 0

        var atoms: [String] = []
        var offset = 0
        while offset + 16 <= data.count {
            let head = [UInt8](data[offset..<(offset + 16)])
            var size = head[0..<4].reduce(0) { $0 << 8 | Int($1) }
            if size == 1 { size = head[8..<16].reduce(0) { $0 << 8 | Int($1) } }
            atoms.append(String(decoding: head[4..<8], as: UTF8.self))
            guard size >= 8 else { break }
            offset += size
        }
        let index = atoms.contains("moov") ? "index first" : "INDEX AT THE END (\(atoms.joined(separator: " ")))"
        let rate = seconds > 0 ? String(format: "%.1f Mbit/s", bytes * 8 / Double(seconds) / 1_000_000) : "?"
        return "\(String(format: "%.0f", bytes / 1_000_000)) MB, \(rate), \(index), first 64 KB in \(answer) ms"
    }
}

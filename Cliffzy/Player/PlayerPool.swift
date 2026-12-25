import AVFoundation

/// Keeps a few ready AVPlayers so the next swipe starts without a spinner.
///
/// Video links are signed by the server and live about 6 hours, so a player is handed out at once
/// and gets its item when the link arrives (AVPlayer starts as soon as an item is set if `play()`
/// was already called). A link close to expiry is fetched again before reuse. Players are keyed by
/// episode ID and evicted least-recently-used, never while they play.
@MainActor
final class PlayerPool {
    typealias Resolver = @Sendable (Episode) async throws -> PlaybackLink

    enum State: Equatable {
        /// Waiting for the link or for data.
        case loading
        case playing
        case paused
        /// The link or the video failed; the text is for the viewer.
        case failed(String)
    }

    private struct Entry {
        let player: AVPlayer
        /// The page that played it last. The feed and the series player share the player of episode 1,
        /// so a page that is going away must not pause a video another page has just started.
        var owner: UUID?
        var expiry: Date?
        var task: Task<Void, Never>?
        var failure: Error?
        var failedAt: Date?
        /// A video that breaks (lost network, expired link) is fetched again once without asking.
        var retriedByItself = false
    }

    private var entries: [String: Entry] = [:]
    private var order: [String] = []
    /// Where to start an episode that has not been loaded yet.
    private var startPositions: [String: Double] = [:]
    private var preloading: Task<Void, Never>?
    private let capacity: Int

    /// Gets the signed link for an episode (`GET /v1/series/{id}/episodes/{n}/playback`).
    var resolver: Resolver?
    /// The server refused the link (402: VIP needed, or another error).
    var onFailure: ((Episode, Error) -> Void)?

    /// Playback speed for every player; `play()` starts at this rate.
    var rate: Float = 1 {
        didSet {
            for entry in entries.values {
                entry.player.defaultRate = rate
                if entry.player.timeControlStatus != .paused { entry.player.rate = rate }
            }
        }
    }

    init(capacity: Int = 7) {
        self.capacity = capacity
    }

    func player(for episode: Episode) -> AVPlayer {
        if let entry = entries[episode.id] {
            touch(episode.id)
            // A failed link is retried at most every 5 s, however often SwiftUI asks for the player.
            let retry = entry.task == nil && (entry.failedAt.map { -$0.timeIntervalSinceNow > 5 } ?? true)
            if (retry || isExpiring(entry)) && entry.player.timeControlStatus != .playing {
                load(episode)
            }
            return entry.player
        }
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = true
        player.defaultRate = rate
        entries[episode.id] = Entry(player: player)
        touch(episode.id)
        load(episode)
        evictIfNeeded()
        return player
    }

    /// Creates players for upcoming episodes so they start buffering.
    func preload(_ episodes: [Episode]) {
        for episode in episodes.prefix(capacity - 1) {
            _ = player(for: episode)
        }
    }

    /// The same, once `current` has started: on a slow network upcoming videos must not take its bandwidth.
    func preload(_ episodes: [Episode], after current: Episode) {
        preloading?.cancel()
        preloading = Task { [weak self] in
            await self?.waitForStart(of: current)
            guard !Task.isCancelled else { return }
            self?.preload(episodes)
        }
    }

    /// Returns when the episode plays, is paused or has failed, or after 10 seconds.
    func waitForStart(of episode: Episode) async {
        let deadline = Date().addingTimeInterval(10)
        while isStarting(episode), Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private func isStarting(_ episode: Episode) -> Bool {
        switch state(of: episode) {
        case .playing, .failed: false
        case .loading: true
        case .paused: duration(of: episode) == nil
        }
    }

    // MARK: Playback

    func play(_ episode: Episode, owner: UUID) {
        let player = player(for: episode)
        entries[episode.id]?.owner = owner
        // An episode that had played to its end starts over.
        if let duration = player.currentItem?.duration, duration.isNumeric, player.currentTime() >= duration {
            seek(player, to: 0)
        }
        player.play()
    }

    func pause(_ episode: Episode, owner: UUID) {
        guard let entry = entries[episode.id], entry.owner == nil || entry.owner == owner else { return }
        entry.player.pause()
    }

    func pauseAll(except episodeID: String? = nil) {
        for (id, entry) in entries where id != episodeID {
            entry.player.pause()
        }
    }

    func state(of episode: Episode) -> State {
        guard let entry = entries[episode.id] else { return .loading }
        if let failure = entry.failure { return .failed(failure.viewerMessage) }
        if let item = entry.player.currentItem, item.status == .failed {
            return .failed(item.error?.viewerMessage ?? "The video stopped loading.")
        }
        switch entry.player.timeControlStatus {
        case .playing: return .playing
        case .paused: return .paused
        default: return .loading
        }
    }

    /// Fetches the link again after a failure and goes on from the same second.
    func reload(_ episode: Episode) {
        guard entries[episode.id] != nil else { return }
        load(episode)
        entries[episode.id]?.player.play()
    }

    /// The first failure is retried silently; returns false when the viewer has to decide.
    func retryByItself(_ episode: Episode) -> Bool {
        guard let entry = entries[episode.id], !entry.retriedByItself, (entry.failure as? APIError) != .vipRequired else { return false }
        entries[episode.id]?.retriedByItself = true
        reload(episode)
        return true
    }

    /// The episode starts here if it has not been loaded yet.
    func setStart(_ seconds: Double, for episode: Episode) {
        guard entries[episode.id]?.player.currentItem == nil else { return }
        startPositions[episode.id] = seconds
    }

    func position(of episode: Episode) -> Double {
        guard let player = entries[episode.id]?.player, player.currentItem != nil else { return startPositions[episode.id] ?? 0 }
        return player.currentTime().seconds
    }

    /// TEMPORARY: for the diagnosis run.
    func describe(_ episode: Episode) -> String {
        guard let entry = entries[episode.id] else { return "no player" }
        let item = entry.player.currentItem
        return "time \(entry.player.currentTime().seconds), item \(item.map { "\($0.currentTime().seconds) of \($0.duration.seconds)" } ?? "none"), status \(entry.player.timeControlStatus.rawValue)"
    }

    /// nil until the video has loaded.
    func duration(of episode: Episode) -> Double? {
        guard let duration = entries[episode.id]?.player.currentItem?.duration, duration.isNumeric else { return nil }
        return duration.seconds
    }

    /// Lets every refused link be fetched again on the next request (VIP just turned on).
    func forgetFailures() {
        for id in entries.keys where entries[id]?.task == nil {
            entries[id]?.failedAt = nil
            entries[id]?.failure = nil
        }
    }

    func removeAll() {
        preloading?.cancel()
        for entry in entries.values {
            entry.task?.cancel()
            entry.player.pause()
        }
        entries.removeAll()
        order.removeAll()
        startPositions.removeAll()
    }

    // MARK: Loading

    private func isExpiring(_ entry: Entry) -> Bool {
        entry.expiry.map { $0.timeIntervalSinceNow < 120 } ?? false
    }

    private func load(_ episode: Episode) {
        guard let resolver else { return }
        let id = episode.id
        entries[id]?.task?.cancel()
        entries[id]?.failure = nil
        entries[id]?.failedAt = nil
        entries[id]?.expiry = nil
        entries[id]?.task = Task { [weak self] in
            do {
                let link = try await resolver(episode)
                guard !Task.isCancelled, let self else { return }
                self.setItem(link, for: id)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.entries[id]?.task = nil
                self.entries[id]?.failure = error
                self.entries[id]?.failedAt = Date()
                self.onFailure?(episode, error)
            }
        }
    }

    private func setItem(_ link: PlaybackLink, for id: String) {
        guard let player = entries[id]?.player else { return }
        let start = player.currentItem == nil ? (startPositions[id] ?? 0) : player.currentTime().seconds
        startPositions[id] = nil
        let item = AVPlayerItem(url: link.url)
        item.preferredForwardBufferDuration = 4
        player.replaceCurrentItem(with: item)
        if start.isFinite, start > 1 { seek(player, to: start) }
        entries[id]?.expiry = link.expiry
    }

    private func seek(_ player: AVPlayer, to seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
    }

    private func touch(_ id: String) {
        order.removeAll { $0 == id }
        order.append(id)
    }

    private func evictIfNeeded() {
        while order.count > capacity {
            guard let index = order.dropLast().firstIndex(where: { entries[$0]?.player.timeControlStatus == .paused }) else { return }
            let id = order.remove(at: index)
            entries[id]?.task?.cancel()
            entries[id] = nil
        }
    }
}

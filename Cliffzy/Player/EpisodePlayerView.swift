import AVFoundation
import Combine
import SwiftUI

struct PlaybackState {
    var currentTime: Double = 0
    var duration: Double = 0
    var isPaused = false
    /// Player controls (scrubber, buttons). Auto-hide after 3 s while playing.
    var controlsVisible = true
    /// Waiting for data long enough to say so.
    var isBuffering = false
    /// What to tell the viewer when the video can't play.
    var failure: String?

    var progress: Double { duration > 0 ? currentTime / duration : 0 }
}

/// One full-screen episode page: plays while active, tap toggles play/pause and controls,
/// and hands the overlay the playback state plus a seek action. Comes back to life by itself after
/// the app was in the background, a phone call or a lost connection.
struct EpisodePlayerView<Overlay: View>: View {
    let pool: PlayerPool
    let episode: Episode
    let isActive: Bool
    /// Poster shown until the first video frame (links are fetched from the server first).
    var backdrop: Series?
    var loops = false
    var onFinished: () -> Void = {}
    @ViewBuilder var content: (PlaybackState, _ seek: @escaping (Double) -> Void) -> Overlay

    @Environment(\.scenePhase) private var scenePhase
    @State private var info = PlaybackState()
    @State private var lastInteraction = Date()
    /// A call or an alarm stopped the video, not the viewer.
    @State private var interrupted = false
    @State private var owner = UUID()

    var body: some View {
        let player = pool.player(for: episode)
        ZStack {
            if let backdrop {
                PosterArt(series: backdrop).ignoresSafeArea()
            }
            VideoSurface(player: player)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { togglePause() }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(info.isPaused ? "Play" : "Pause")
                .accessibilityValue(statusText)
                .accessibilityIdentifier(isActive ? "video" : "video-offscreen")

            if info.failure != nil {
                EmptyView()
            } else if info.isBuffering {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                    .allowsHitTesting(false)
            } else if info.isPaused {
                Image(systemName: "play.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(radius: 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }

            content(info) { seek(to: $0) }

            if let failure = info.failure { failureNotice(failure) }
        }
        .onAppear { updatePlayback() }
        .onChange(of: isActive) { updatePlayback() }
        .onChange(of: scenePhase) {
            // iOS pauses video in the background and does not start it again.
            if scenePhase == .active { resumeIfPlaying() }
        }
        .onDisappear { pool.pause(episode, owner: owner) }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: DispatchQueue.main)) { note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            if type == .began {
                interrupted = isActive && !info.isPaused
            } else if interrupted {
                interrupted = false
                info.isPaused = false
                resumeIfPlaying()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime).receive(on: DispatchQueue.main)) { note in
            guard isActive, (note.object as? AVPlayerItem) === player.currentItem else { return }
            if loops {
                pool.play(episode, owner: owner)
            } else {
                onFinished()
            }
        }
        .task(id: isActive) {
            guard isActive else { return }
            await watchPlayback()
        }
        .task(id: lastInteraction) {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, !info.isPaused else { return }
            withAnimation(.easeOut(duration: 0.25)) { info.controlsVisible = false }
        }
    }

    private var statusText: String {
        if info.failure != nil { return "Not playing" }
        if info.isPaused { return "Paused" }
        return info.isBuffering || info.duration == 0 ? "Loading" : "Playing"
    }

    private func failureNotice(_ message: String) -> some View {
        VStack(spacing: 14) {
            Text("This episode didn't load")
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
            Button("Try again") {
                info.failure = nil
                info.isBuffering = true
                pool.reload(episode)
            }
            .buttonStyle(CapsuleButtonStyle())
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: 250)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    // MARK: Playback

    /// Reads the player four times a second while this page is on screen.
    private func watchPlayback() async {
        var waiting = 0
        var stopped = 0
        while !Task.isCancelled {
            if let duration = pool.duration(of: episode) { info.duration = duration }
            info.currentTime = pool.position(of: episode)

            switch pool.state(of: episode) {
            case .playing:
                (waiting, stopped) = (0, 0)
                info.failure = nil
            case .loading:
                // A failure notice stays up while the pool quietly tries again.
                waiting += 1
                stopped = 0
            case .paused:
                waiting = 0
                // Stopped by the system (headphones unplugged) or at the end with autoplay off.
                stopped += info.isPaused || UIApplication.shared.applicationState != .active ? 0 : 1
                if stopped >= 3 {
                    stopped = 0
                    info.isPaused = true
                    info.controlsVisible = true
                }
            case .failed(let message):
                waiting = 0
                if !pool.retryByItself(episode) { info.failure = message }
            }
            info.isBuffering = waiting >= 3
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func updatePlayback() {
        if isActive {
            info.isPaused = false
            info.controlsVisible = true
            lastInteraction = .now
            pool.play(episode, owner: owner)
        } else {
            pool.pause(episode, owner: owner)
        }
    }

    private func resumeIfPlaying() {
        guard isActive, !info.isPaused else { return }
        pool.play(episode, owner: owner)
    }

    private func togglePause() {
        withAnimation(.easeOut(duration: 0.2)) {
            info.isPaused.toggle()
            info.controlsVisible = true
        }
        lastInteraction = .now
        if info.isPaused {
            pool.pause(episode, owner: owner)
        } else {
            pool.play(episode, owner: owner)
        }
    }

    private func seek(to seconds: Double) {
        info.currentTime = seconds
        lastInteraction = .now
        pool.player(for: episode).seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

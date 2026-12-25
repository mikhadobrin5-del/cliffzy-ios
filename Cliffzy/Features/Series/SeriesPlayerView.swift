import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// Full-screen series player: swipe up for the next episode. A locked episode shows the VIP offer in
/// place, and the page after the last episode leads into the next series.
struct SeriesPlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    let series: Series
    let startEpisode: Int
    var showsEpisodesOnAppear = false

    /// Set when the viewer goes on to another series from the last page.
    @State private var following: Series?
    @State private var loaded: Series?
    @State private var loadError: String?
    /// Episode number on screen; `episodeCount + 1` is the "Up next" page.
    @State private var currentNumber: Int?
    /// The pager appears once it knows where to start, so it never flashes episode 1.
    @State private var ready = false
    @State private var showEpisodes = false
    @AppStorage("settings.autoplay") private var autoplay = true
    @AppStorage("player.speed") private var speed = 1.0

    private var shown: Series { loaded ?? following ?? series }
    private var upNext: Series? { app.nextSeries(after: shown.id) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()
                if ready {
                    pager(insets: proxy.safeAreaInsets)
                } else if let loadError {
                    LoadErrorView(message: loadError) {
                        Task { await load(startAt: startEpisode) }
                    }
                } else {
                    PosterArt(series: shown)
                        .overlay(Color.black.opacity(0.35))
                        .overlay { ProgressView().tint(.white) }
                        .ignoresSafeArea()
                }
                topBar
            }
        }
        .task {
            app.players.rate = Float(speed)
            await load(startAt: startEpisode)
            if showsEpisodesOnAppear { showEpisodes = true }
        }
        .onChange(of: speed) { app.players.rate = Float(speed) }
        .onChange(of: currentNumber) { oldValue, _ in episodeDidChange(from: oldValue) }
        .onChange(of: app.account.isVIP) { episodeDidChange(from: nil) }
        .onChange(of: scenePhase) {
            if scenePhase == .background { saveProgress(of: currentNumber) }
        }
        .task(id: currentNumber) {
            // The app can be closed at any moment, so the position is not left for the end.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if !Task.isCancelled { saveProgress(of: currentNumber) }
            }
        }
        .onDisappear {
            saveProgress(of: currentNumber)
            app.players.rate = 1
            app.playerClosed()
        }
        .sensoryFeedback(.selection, trigger: currentNumber)
        .sensoryFeedback(.success, trigger: app.account.isVIP)
        .sheet(isPresented: $showEpisodes) {
            EpisodesSheet(series: shown, current: currentNumber) { number in
                showEpisodes = false
                move(to: number)
            }
        }
    }

    private func load(startAt number: Int) async {
        loadError = nil
        let requested = following ?? series
        do {
            let detailed = try await app.detailedSeries(requested, refresh: !requested.hasEpisodes)
            guard requested.id == (following ?? series).id else { return }
            if currentNumber == nil {
                let first = min(max(number, 1), max(detailed.episodeCount, 1))
                resume(detailed, at: first)
                currentNumber = first
            }
            loaded = detailed
            ready = true
        } catch {
            if !ready { loadError = error.viewerMessage }
        }
    }

    /// Goes on from the second where the viewer left this episode, unless that was its end.
    private func resume(_ series: Series, at number: Int) {
        guard let episode = series.episode(number: number) else { return }
        let position = Double(app.library.resumePosition(for: series.id, episode: number))
        if position > 3, position < episode.duration - 5 {
            app.players.setStart(position, for: episode)
        }
    }

    // MARK: Pages

    private func pager(insets: EdgeInsets) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(shown.episodes) { episode in
                    page(for: episode, insets: insets)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(episode.number)
                }
                if let upNext {
                    UpNextView(series: upNext, buttonTitle: upNextTitle(upNext), insets: insets)
                    .containerRelativeFrame([.horizontal, .vertical])
                    .id(shown.episodeCount + 1)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentNumber)
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) { upNextButton(insets: insets) }
        .ignoresSafeArea()
        .id(shown.id)
    }

    /// Over the pager, not in its last page: for about a second after a page has slid in by itself the
    /// scroll view takes the first tap to stop its own movement, and the button did nothing.
    private func upNextButton(insets: EdgeInsets) -> some View {
        ZStack {
            if let upNext, currentNumber == shown.episodeCount + 1 {
                Button(upNextTitle(upNext)) { open(upNext) }
                    .buttonStyle(.cliffzy())
                    .padding(.horizontal, Theme.Spacing.margin)
                    .padding(.bottom, UpNextView.bottomPadding(insets))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: currentNumber)
    }

    @ViewBuilder
    private func page(for episode: Episode, insets: EdgeInsets) -> some View {
        if app.access(for: episode).isPlayable {
            EpisodePlayerView(
                pool: app.players,
                episode: episode,
                isActive: currentNumber == episode.number && !showEpisodes,
                backdrop: shown,
                onFinished: {
                    app.episodeFinished()
                    trace("finished \(episode.number), position \(seconds(of: episode))")
                    if episode.number == shown.episodeCount { app.library.markFinished(shown.id) }
                    if autoplay { move(to: episode.number + 1) }
                }
            ) { info, seek in
                PlayerControls(
                    series: shown,
                    episode: episode,
                    info: info,
                    insets: insets,
                    seek: seek,
                    onEpisodes: { showEpisodes = true },
                    onNext: { move(to: episode.number + 1) }
                )
            }
        } else {
            LockedEpisodeView(series: shown, episode: episode, insets: insets)
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 4) {
            Button {
                app.players.pauseAll()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3.bold())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            VStack(alignment: .leading, spacing: 1) {
                Text(shown.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Text("Episode \(min(currentNumber ?? startEpisode, shown.episodeCount)) of \(shown.episodeCount)")
                    .font(.footnote)
            }
            Spacer(minLength: 8)
            if isPlaying { speedMenu }
        }
        .foregroundStyle(.white)
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .background(alignment: .top) {
            Theme.Gradients.scrimTop
                .frame(height: 170)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private var isPlaying: Bool {
        guard let currentNumber, let episode = shown.episode(number: currentNumber) else { return false }
        return app.access(for: episode).isPlayable
    }

    private var speedMenu: some View {
        Menu {
            Picker("Speed", selection: $speed) {
                ForEach([1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                    Text(Self.speedLabel(value)).tag(value)
                }
            }
        } label: {
            Text(Self.speedLabel(speed))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 52, minHeight: 36)
                .background(.ultraThinMaterial, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Playback speed")
        .accessibilityValue(Self.speedLabel(speed))
    }

    /// 1.5 → "1.5×"
    static func speedLabel(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...2))))×"
    }

    // MARK: Moving between episodes

    private func episodeDidChange(from previous: Int?) {
        trace("page \(previous.map(String.init) ?? "nil") -> \(currentNumber.map(String.init) ?? "nil") of \(shown.id), position \(previous.flatMap { shown.episode(number: $0) }.map { seconds(of: $0) } ?? -1)")
        saveProgress(of: previous)
        guard let number = currentNumber, let episode = shown.episode(number: number) else {
            app.players.pauseAll()
            return
        }
        app.players.pauseAll(except: episode.id)
        guard app.access(for: episode).isPlayable else {
            // The first locked episode is where the viewer got to; swiping past more of them is not progress.
            if let before = shown.episode(number: number - 1), app.access(for: before).isPlayable {
                app.library.recordWatched(seriesID: shown.id, episodeNumber: number)
            }
            return
        }
        app.library.recordWatched(seriesID: shown.id, episodeNumber: number, positionSec: seconds(of: episode))
        let upcoming = shown.episodes
            .filter { $0.number > number && app.access(for: $0).isPlayable }
            .prefix(2)
        app.players.preload(Array(upcoming), after: episode)
    }

    /// Where the viewer stopped in an episode, for Continue watching.
    private func saveProgress(of number: Int?) {
        guard let number, let episode = shown.episode(number: number), app.access(for: episode).isPlayable else { return }
        let position = seconds(of: episode)
        guard position > 0 else { return }
        app.library.recordWatched(seriesID: shown.id, episodeNumber: number, positionSec: position)
        let duration = app.players.duration(of: episode) ?? episode.duration
        if number == shown.episodeCount, duration > 0, Double(position) >= duration - 5 {
            app.library.markFinished(shown.id)
        }
    }

    private func seconds(of episode: Episode) -> Int {
        let position = app.players.position(of: episode)
        return position.isFinite ? max(Int(position), 0) : 0
    }

    /// TEMPORARY: what the player did, for the diagnosis run.
    private func trace(_ text: String) {
        #if DEBUG
        guard let name = UserDefaults.standard.string(forKey: "CliffzyTrace") else { return }
        TouchTrace.write("\(name) \(text)")
        TouchTrace.install()
        #endif
    }

    private func upNextTitle(_ next: Series) -> String {
        if app.library.finishedSeriesIDs.contains(next.id) { return "Watch again" }
        let episode = app.resumeEpisode(for: next)
        return episode > 1 ? "Continue episode \(episode)" : "Watch episode 1"
    }

    private func move(to number: Int) {
        let last = shown.episodeCount + (upNext == nil ? 0 : 1)
        guard (1...max(last, 1)).contains(number) else { return }
        if reduceMotion {
            currentNumber = number
        } else {
            let slide = UserDefaults.standard.double(forKey: "CliffzySlowSlide")
            if slide > 0, number > shown.episodeCount {
                withAnimation(.linear(duration: slide)) { currentNumber = number }
            } else {
                withAnimation { currentNumber = number }
            }
        }
    }

    private func open(_ next: Series) {
        trace("open \(next.id)")
        let start = app.resumeEpisode(for: next)
        following = next
        loaded = nil
        ready = false
        currentNumber = nil
        Task { await load(startAt: start) }
    }
}

// MARK: - Controls over the video

private struct PlayerControls: View {
    let series: Series
    let episode: Episode
    let info: PlaybackState
    let insets: EdgeInsets
    let seek: (Double) -> Void
    let onEpisodes: () -> Void
    let onNext: () -> Void

    @State private var scrubValue: Double?

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.Gradients.scrimBottom
                .frame(height: 260)
                .opacity(controlsShown ? 1 : 0.5)
                .allowsHitTesting(false)
            ActionRail(
                series: series,
                shareText: "Watch \"\(series.title)\" episode \(episode.number) on Cliffzy",
                onEpisodes: onEpisodes
            )
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.bottom, insets.bottom + 240)
            if controlsShown {
                VStack(spacing: 12) {
                    scrubber
                    if episode.number < series.episodeCount {
                        Button("Next: episode \(episode.number + 1)", action: onNext)
                            .buttonStyle(.cliffzy(.glass))
                    }
                }
                .padding(.horizontal, Theme.Spacing.margin)
                .padding(.bottom, max(insets.bottom, 16))
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private var controlsShown: Bool { info.controlsVisible || info.isPaused || scrubValue != nil }

    private var scrubber: some View {
        HStack(spacing: 12) {
            Text((scrubValue ?? info.currentTime).clockFormatted)
            Slider(
                value: Binding(
                    get: { min(scrubValue ?? info.currentTime, max(info.duration, 1)) },
                    set: { scrubValue = $0 }
                ),
                in: 0...max(info.duration, 1),
                onEditingChanged: { editing in
                    if !editing, let value = scrubValue {
                        seek(value)
                        scrubValue = nil
                    }
                }
            )
            .tint(Theme.Colors.accent)
            .accessibilityLabel("Playback position")
            Text(info.duration.clockFormatted)
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(.white)
    }
}

// MARK: - Pages without video

/// A locked episode: the series' poster, one line on why, and the VIP offer ready to buy.
private struct LockedEpisodeView: View {
    let series: Series
    let episode: Episode
    let insets: EdgeInsets

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background { PosterArt(series: series) }
        .clipped()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: insets.top + 120)
            Text("See what happens next")
                .posterLettering(46, relativeTo: .largeTitle)
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.body)
                .foregroundStyle(Theme.Colors.textSecondary)
            VIPOfferView()
        }
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, max(insets.bottom, 12))
        .background(alignment: .bottom) {
            Theme.Gradients.scrimBottom.frame(height: 640).allowsHitTesting(false)
        }
    }

    private var explanation: String {
        let rest = "VIP opens episode \(episode.number) and every other series on Cliffzy."
        guard let free = series.freeEpisodes, free > 0 else { return rest }
        return "The first \(free) episodes were free. \(rest)"
    }
}

/// After the last episode: the next series, one tap from its first episode. The button itself lies over
/// the pager; the page keeps its place free.
private struct UpNextView: View {
    let series: Series
    let buttonTitle: String
    let insets: EdgeInsets

    static func bottomPadding(_ insets: EdgeInsets) -> CGFloat { max(insets.bottom, 12) + 10 }

    var body: some View {
        PosterArt(series: series)
            .overlay(alignment: .bottom) {
                Theme.Gradients.scrimBottom.frame(height: 460)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Up next")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Text(series.title)
                        .posterLettering(46, relativeTo: .largeTitle)
                        .foregroundStyle(.white)
                        .minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    Button(buttonTitle) {}
                        .buttonStyle(.cliffzy())
                        .hidden()
                }
                .padding(.horizontal, Theme.Spacing.margin)
                .padding(.bottom, Self.bottomPadding(insets))
            }
    }
}

#if DEBUG
/// TEMPORARY: where a touch lands and whether the page under it is still sliding.
@MainActor
final class TouchTrace: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private static var installed: TouchTrace?

    static func write(_ text: String) {
        let line = "TRACE \(String(format: "%.2f", Date().timeIntervalSince1970)) \(text)\n"
        guard let file = FileHandle(forWritingAtPath: "/tmp/cliffzy-trace.txt") else { return }
        file.seekToEndOfFile()
        file.write(Data(line.utf8))
        try? file.close()
    }

    static func install() {
        guard installed == nil,
              let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let recognizer = TouchTrace(target: nil, action: nil)
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = recognizer
        window.addGestureRecognizer(recognizer)
        installed = recognizer
    }

    func gestureRecognizer(_ first: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        let point = touch.location(in: nil)
        var parts = ["touch y=\(Int(point.y))"]
        var view = touch.view
        while let current = view {
            if let scroll = current as? UIScrollView, scroll.bounds.height > 0 {
                let shown = scroll.layer.presentation()?.bounds.minY ?? -1
                parts.append(String(format: "page %.3f drawn %.3f decelerating %d", scroll.contentOffset.y / scroll.bounds.height, shown / scroll.bounds.height, scroll.isDecelerating ? 1 : 0))
            }
            view = current.superview
        }
        Self.write(parts.joined(separator: ", "))
        state = .failed
    }
}
#endif

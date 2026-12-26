import AVFoundation
import SwiftUI

@main
struct CliffzyApp: App {
    init() {
        // Play sound even when the silent switch is on, like every video app.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        // Posters stay on disk for a day (the server's max-age), so shelves do not flash on every launch.
        URLCache.shared = URLCache(memoryCapacity: 40 << 20, diskCapacity: 200 << 20)
        #if DEBUG
        // UI tests set the one switch in Profile this way.
        if let autoplay = UserDefaults.standard.string(forKey: "CliffzyAutoplay") {
            UserDefaults.standard.set(autoplay == "YES", forKey: "settings.autoplay")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            // Unit tests run inside the app and need it quiet: a second listener would take their purchases.
            if !Self.hostsUnitTests { AppRoot() }
        }
    }

    private static var hostsUnitTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
    }
}

private struct AppRoot: View {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        RootTabView()
            .environment(model)
            .preferredColorScheme(.dark)
            .task { await model.start() }
            .onOpenURL { model.open($0) }
            .onChange(of: scenePhase) {
                switch scenePhase {
                case .active: Task { await model.becameActive() }
                case .background: model.movedToBackground()
                default: break
                }
            }
    }
}

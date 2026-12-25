import Foundation

enum AppConfig {
    /// The Cliffzy server, from the `-CliffzyAPI <url>` launch argument (to try another server from
    /// Xcode) or the `API_BASE_URL` build setting via Info.plist. HTTPS only.
    static var apiBaseURL: URL? {
        let defaults = UserDefaults.standard.string(forKey: "CliffzyAPI")
        let plist = Bundle.main.object(forInfoDictionaryKey: "CliffzyAPIBaseURL") as? String
        for value in [defaults, plist] {
            guard let value, !value.isEmpty, !value.hasPrefix("$("),
                  let url = URL(string: value.hasSuffix("/") ? value : value + "/"), url.scheme == "https"
            else { continue }
            return url
        }
        return nil
    }

    /// The real server, or the in-memory demo for `-CliffzyScreen` screenshots and builds without a server URL.
    /// `-CliffzyServer live` keeps the real server for a requested screen, `-CliffzyServer demo` uses the demo
    /// for an ordinary launch.
    static func makeAPI() -> any CliffzyAPI {
        let server = UserDefaults.standard.string(forKey: "CliffzyServer")
        if server != "demo", DemoScreen.requested == nil || server == "live", let url = apiBaseURL {
            return RemoteAPI(baseURL: url)
        }
        return DemoAPI()
    }

    /// Legal pages served by the backend, in the version about App Store subscriptions.
    static var privacyURL: URL { page("ios/privacy") }
    static var termsURL: URL { page("ios/terms") }
    static let supportEmail = "support@buzzard.world"

    /// Share link: the server sends iPhones to the App Store and others to Google Play.
    static func shareURL(for seriesID: String) -> URL {
        page("s/\(seriesID)")
    }

    /// The series in a shared link, or nil for any other URL.
    static func seriesID(from url: URL) -> String? {
        let parts: [String]
        if url.scheme == "cliffzy" {
            parts = [url.host()].compactMap { $0 } + url.pathComponents.filter { $0 != "/" }
        } else if url.scheme == "https", url.host() == page("s").host() {
            parts = url.pathComponents.filter { $0 != "/" }
        } else {
            return nil
        }
        guard parts.count == 2, parts[0] == "s" else { return nil }
        return parts[1]
    }

    private static func page(_ path: String) -> URL {
        (apiBaseURL ?? URL(string: "https://cliffzy-api.onrender.com/")!).appending(path: path)
    }
}

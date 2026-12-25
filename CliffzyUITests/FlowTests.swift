import XCTest

/// Walks through the app the way a viewer does. Runs on the in-memory demo server with short clips
/// drawn on the device, so nothing depends on the network, the catalog or real purchases.
class DemoAppTestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    func launch(clip: Int = 40, autoplay: Bool = true, _ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = [
            "-CliffzyServer", "demo",
            "-CliffzyDemoClip", "\(clip)",
            "-CliffzyAutoplay", autoplay ? "YES" : "NO",
            // A clean viewer: launch arguments win over what an earlier test saved.
            "-library.finished", "()",
            "-library.liked", "()",
            "-rating.askedVersion", "1.0.0",
        ] + extra
        app.launch()
    }

    var video: XCUIElement { app.descendants(matching: .any).matching(identifier: "video").firstMatch }

    var isPlaying: Bool { video.exists && video.value as? String == "Playing" }

    /// What a failure message says was on screen.
    var screen: String {
        "video \(video.exists ? "\(video.value ?? "?")" : "missing"), texts: " + app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label).joined(separator: " | ")
    }

    /// Long enough for a busy build machine, which also draws the clips itself.
    func waitForVideo(_ value: String = "Playing", seconds: Double = 60, file: StaticString = #filePath, line: UInt = #line) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND value == %@", value), object: video)
        let result = XCTWaiter().wait(for: [ready], timeout: seconds)
        XCTAssertEqual(result, .completed, result == .completed ? "" : "expected \(value), got \(screen)", file: file, line: line)
    }

    func waitFor(_ element: XCUIElement, seconds: Double = 15, file: StaticString = #filePath, line: UInt = #line) {
        let appeared = element.waitForExistence(timeout: seconds)
        XCTAssertTrue(appeared, appeared ? "" : "\(element) did not appear, got \(screen)", file: file, line: line)
    }

    func text(_ value: String) -> XCUIElement { app.staticTexts[value].firstMatch }

    func button(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    func button(startingWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", prefix)).firstMatch
    }

    /// The buttons over the video belong to several pages at once; this taps the one on screen.
    func tapVisible(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let matches = app.buttons.matching(identifier: label)
        waitFor(matches.firstMatch, file: file, line: line)
        let window = app.windows.firstMatch.frame
        let visible = matches.allElementsBoundByIndex.first { window.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) && $0.isHittable }
        guard let visible else { return XCTFail("no visible \(label)", file: file, line: line) }
        visible.tap()
    }

    /// Taps a button on a page that slides in by itself. XCTest works out where to tap before it taps,
    /// so on a page that still moves the tap lands beside the button.
    func tapOnceStill(_ element: XCUIElement, seconds: Double = 60, file: StaticString = #filePath, line: UInt = #line) {
        waitFor(element, seconds: seconds, file: file, line: line)
        let window = app.windows.firstMatch.frame
        let deadline = Date().addingTimeInterval(20)
        var last = CGRect.null
        while Date() < deadline {
            let frame = element.frame
            if frame == last, window.contains(frame) { break }
            last = frame
            usleep(300_000)
        }
        element.tap()
    }

    func openFirstSeries() {
        waitForVideo()
        tapVisible("Watch all 40 episodes")
        waitFor(text("Episode 1 of 40"))
        waitForVideo()
    }
}

final class FlowTests: DemoAppTestCase {
    func testFeedRunsIntoEpisodeTwoAndPlaysOnAfterClosing() {
        launch(clip: 8)
        waitForVideo()
        waitFor(text("Episode 2 of 40"), seconds: 40)
        waitForVideo()
        button("Back").tap()
        waitForVideo()
    }

    /// Closing the player on the episode the feed shows must not leave the feed frozen.
    func testFeedPlaysAfterClosingItsOwnEpisode() {
        launch()
        openFirstSeries()
        button("Back").tap()
        waitFor(button("For You"))
        sleep(2)
        waitForVideo(seconds: 10)
        app.swipeUp()
        waitForVideo()
    }

    func testLockedEpisodeOpensRightAfterBuyingVIP() {
        launch()
        waitForVideo()
        tapVisible("Episodes")
        waitFor(button("Episode 6, VIP"))
        button("Episode 6, VIP").tap()
        waitFor(text("Episode 6 of 40"))
        waitFor(button("Get VIP for $2.99 per week"))
        XCTAssertTrue(app.descendants(matching: .any)["Terms of Use"].firstMatch.exists)
        button("Get VIP for $2.99 per week").tap()
        waitForVideo()
        XCTAssertTrue(text("Episode 6 of 40").exists)
    }

    func testLastEpisodeLeadsIntoTheNextSeries() {
        launch(clip: 30)
        waitForVideo()
        button("Get VIP").tap()
        waitFor(button("Get VIP for $2.99 per week"))
        button("Get VIP for $2.99 per week").tap()
        waitForVideo()
        tapVisible("Episodes")
        waitFor(button("31–40"))
        button("31–40").tap()
        waitFor(button("Episode 40, Open"))
        button("Episode 40, Open").tap()
        waitFor(text("Episode 40 of 40"))
        tapOnceStill(button("Watch episode 1"))
        waitFor(text("Episode 1 of 32"))
        waitForVideo()
        button("Back").tap()
        // The finished series starts over instead of offering its last second.
        waitFor(button("Watch again"))
    }

    func testSavedAndStartedSeriesAreInMyList() {
        launch()
        openFirstSeries()
        tapVisible("Save")
        app.swipeUp()
        waitFor(text("Episode 2 of 40"))
        waitForVideo()
        sleep(5)
        button("Back").tap()
        waitFor(button("Continue episode 2"))
        app.tabBars.buttons["My List"].tap()
        let row = button("Continue The Billionaire's Secret Bride, episode 2 of 40")
        waitFor(row)
        waitFor(text("Saved"))
        row.tap()
        waitFor(text("Episode 2 of 40"))
        waitForVideo()
    }

    func testDiscoverFiltersAndFindsSeries() {
        launch()
        waitForVideo()
        app.tabBars.buttons["Discover"].tap()
        waitFor(button(startingWith: "Reborn to Take Revenge"))
        button("Billionaire").tap()
        waitFor(button(startingWith: "My Husband Is the Boss"))
        XCTAssertFalse(button(startingWith: "Reborn to Take Revenge").exists)

        let field = app.searchFields.firstMatch
        waitFor(field)
        field.tap()
        field.typeText("mafia")
        let found = button(startingWith: "The Mafia Don's Nanny")
        waitFor(found)
        found.tap()
        waitFor(text("Episode 1 of 30"))
        waitForVideo()
    }

    func testProfileRowsWork() {
        launch()
        waitForVideo()
        app.tabBars.buttons["Profile"].tap()
        waitFor(button("Restore purchases"))
        for title in ["Help and support", "Terms of Use", "Privacy Policy", "Delete account"] {
            XCTAssertTrue(app.descendants(matching: .any)[title].firstMatch.exists, title)
        }
        button("Restore purchases").tap()
        waitFor(text("No active VIP was found for this Apple Account."))
        button("OK").tap()

        button("Get VIP").tap()
        waitFor(button("Get VIP for $2.99 per week"))
        button("Close").tap()

        waitFor(button("Delete account"))
        button("Delete account").tap()
        let confirm = app.sheets.buttons["Delete account"].firstMatch
        if confirm.waitForExistence(timeout: 5) {
            confirm.tap()
        } else {
            // iOS 26 shows the confirmation as a popover instead of a sheet.
            let buttons = app.buttons.matching(identifier: "Delete account").allElementsBoundByIndex
            buttons.last?.tap()
        }
        waitFor(text("Your account and its data were deleted."))
    }

    func testVideoComesBackAfterTheBackground() {
        launch()
        openFirstSeries()
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        waitForVideo(seconds: 15)

        // Paused by the viewer stays paused.
        video.tap()
        waitForVideo("Paused", seconds: 5)
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        waitForVideo("Paused", seconds: 10)
        video.tap()
        waitForVideo(seconds: 10)
    }

    func testAutoplayOffStopsAtTheEndAndReplays() {
        launch(clip: 25, autoplay: false)
        openFirstSeries()
        waitForVideo("Paused", seconds: 60)
        XCTAssertTrue(text("Episode 1 of 40").exists)
        video.tap()
        waitForVideo(seconds: 10)
    }

    func testSharedLinkOpensTheSeries() {
        launch()
        waitForVideo()
        XCUIDevice.shared.system.open(URL(string: "cliffzy://s/demo-3")!)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if ask.waitForExistence(timeout: 4) { ask.tap() }
        waitFor(text("Episode 1 of 36"))
        waitForVideo()
    }

    func testBrokenVideoOffersToTryAgain() {
        launch(["-CliffzyDemoFail", "playback"])
        tryAgainUntilItPlays()
    }

    func testBrokenCatalogOffersToTryAgain() {
        launch(["-CliffzyDemoFail", "home"])
        tryAgainUntilItPlays()
    }

    /// The first tries can fail again: the button has to come back each time.
    private func tryAgainUntilItPlays() {
        let again = button("Try again")
        waitFor(again, seconds: 30)
        let deadline = Date().addingTimeInterval(120)
        while !isPlaying, Date() < deadline {
            if again.exists, again.isHittable { again.tap() }
            usleep(500_000)
        }
        XCTAssertTrue(isPlaying, "the video never started, got \(screen)")
    }
}

/// Every control that matters is on screen and can be tapped. Also run on the smallest iPhone,
/// which is close to what App Review sees when an iPhone app runs on an iPad.
final class LayoutTests: DemoAppTestCase {
    private func assertReachable(_ labels: [String], file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        // A page may still be sliding in.
        let deadline = Date().addingTimeInterval(15)
        for label in labels {
            let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label))
            var reachable = false
            repeat {
                reachable = matches.allElementsBoundByIndex.contains { window.contains($0.frame) && $0.isHittable }
                if !reachable { usleep(500_000) }
            } while !reachable && Date() < deadline
            XCTAssertTrue(reachable, "\(label) is not fully on screen", file: file, line: line)
        }
    }

    func testFeedAndPlayer() {
        launch()
        waitForVideo()
        assertReachable(["Get VIP", "Like", "Save", "Episodes", "Share", "Watch all 40 episodes", "For You", "Profile"])
        tapVisible("Watch all 40 episodes")
        waitFor(text("Episode 1 of 40"))
        waitForVideo()
        assertReachable(["Back", "Playback speed", "Like", "Save", "Episodes", "Share"])
    }

    func testPaywall() {
        launch(["-CliffzyScreen", "paywall"])
        waitFor(button("Get VIP for $2.99 per week"), seconds: 30)
        sleep(2)
        assertReachable(["Close", "Get VIP for $2.99 per week", "Restore", "Terms of Use", "Privacy Policy"])
    }

    func testLockedEpisode() {
        launch(["-CliffzyScreen", "locked"])
        waitFor(button("Get VIP for $2.99 per week"), seconds: 30)
        sleep(2)
        assertReachable(["Back", "Get VIP for $2.99 per week", "Restore", "Terms of Use", "Privacy Policy"])
    }
}

/// The app with the real catalog, start to finish. CI runs it as a separate step that does not block
/// the build; it prints what it saw, never pictures.
final class LiveFlowTests: DemoAppTestCase {
    func testRealCatalogPlaysInTheFeed() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CLIFFZY_LIVE"] == "1", "Set CLIFFZY_LIVE=1 to run")
        app = XCUIApplication()
        app.launchArguments = ["-library.finished", "()"]
        app.launch()
        for page in 1...5 {
            let started = Date()
            waitForVideo(seconds: 60)
            print("LIVE feed page \(page): playing after \(String(format: "%.1f", -started.timeIntervalSinceNow)) s")
            if page < 5 { app.swipeUp() }
        }
        tapVisible("Episodes")
        let locked = app.buttons.matching(NSPredicate(format: "label ENDSWITH ', VIP'")).firstMatch
        waitFor(locked, seconds: 30)
        print("LIVE first locked cell: \(locked.label)")
        locked.tap()
        waitFor(button("Restore"), seconds: 30)
        button("Back").tap()
        waitForVideo(seconds: 60)
        print("LIVE feed plays on after the locked episode")
    }
}

import XCTest

/// TEMPORARY: the button over the pager must answer the first tap; and how soon do ordinary pages answer?
final class DiagnoseTests: DemoAppTestCase {
    func testA_UpNextSlowSlide() { upNext("slow", slide: 4) }
    func testB_UpNext() { upNext("normal", slide: 0) }

    /// Taps the place of the "Next" button again and again, without asking the app in between.
    func testC_NextQuickly() {
        launch(clip: 30, ["-CliffzyTrace", "next"])
        buyVIP()
        tapVisible("Watch all 40 episodes")
        waitFor(text("Episode 1 of 40"))
        waitForVideo()
        app.buttons["Back"].firstMatch.tap()
        waitForVideo()
        tapVisible("Watch all 40 episodes")
        waitFor(button("Next: episode 2"))
        let frame = button("Next: episode 2").frame
        let place = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        for _ in 0..<12 { place.tap() }
        usleep(2_000_000)
        print("LIVE next: button \(frame), after 12 taps: \(screen)")
    }

    private func buyVIP() {
        waitForVideo()
        button("Get VIP").tap()
        waitFor(button("Get VIP for $2.99 per week"))
        button("Get VIP for $2.99 per week").tap()
        waitForVideo()
    }

    private func upNext(_ name: String, slide: Int) {
        for round in 1...4 {
            launch(clip: 20, ["-CliffzyTrace", "\(name)\(round)", "-CliffzySlowSlide", "\(slide)"])
            buyVIP()
            tapVisible("Episodes")
            waitFor(button("31–40"))
            button("31–40").tap()
            waitFor(button("Episode 40, Open"))
            button("Episode 40, Open").tap()
            waitFor(text("Episode 40 of 40"))
            let next = button("Watch episode 1")
            waitFor(next, seconds: 60)
            next.tap()
            let opened = text("Episode 1 of 32").waitForExistence(timeout: 15)
            var line = "LIVE \(name)\(round) opened=\(opened)"
            if !opened {
                line += ", screen: \(screen), button y=\(next.exists ? "\(Int(next.frame.midY))" : "none")"
                if next.exists { next.tap() }
                line += ", second tap opened=\(text("Episode 1 of 32").waitForExistence(timeout: 8))"
            }
            button("Back").tap()
            line += ", watch again=\(button("Watch again").waitForExistence(timeout: 8))"
            print(line)
        }
    }
}

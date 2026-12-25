import XCTest

/// TEMPORARY: a slower slide makes the tap land while the page still moves. Prints, never fails by itself.
final class DiagnoseTests: DemoAppTestCase {
    /// As in the test that failed: tap the moment the button exists.
    func testA_TapWhileThePageSlides() { rounds("moving", still: false, slide: 4) }
    /// As in the corrected test: tap once the button stands still.
    func testB_TapOnceStill() { rounds("still", still: true, slide: 4) }

    private func rounds(_ name: String, still: Bool, slide: Int) {
        for round in 1...4 {
            launch(clip: 20, ["-CliffzyTrace", "\(name)\(round)", "-CliffzySlowSlide", "\(slide)"])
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
            let next = button("Watch episode 1")
            if still {
                tapOnceStill(next)
            } else {
                waitFor(next, seconds: 60)
                next.tap()
            }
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

import XCTest

/// TEMPORARY: finds out why "Watch episode 1" did not open the next series. Never fails, only prints.
final class DiagnoseTests: DemoAppTestCase {
    /// The tap comes the moment the button exists, exactly as in the test that failed.
    func testTapTheMomentTheButtonExists() {
        for round in 1...10 {
            launch(clip: round < 6 ? 30 : 20, ["-CliffzyTrace", "round\(round)"])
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
            waitFor(next, seconds: 60)
            let seen = Date()
            next.tap()
            let tapped = Date()
            let opened = text("Episode 1 of 32").waitForExistence(timeout: 8)
            var line = "LIVE round\(round) button seen at \(String(format: "%.2f", seen.timeIntervalSince1970)), tap done \(String(format: "%.2f", tapped.timeIntervalSince1970)), opened=\(opened)"
            if !opened {
                line += ", button now y=\(next.exists ? "\(Int(next.frame.minY))" : "none")"
                if next.exists { next.tap() }
                line += ", second tap opened=\(text("Episode 1 of 32").waitForExistence(timeout: 8))"
            }
            button("Back").tap()
            line += ", watch again=\(button("Watch again").waitForExistence(timeout: 8))"
            print(line)
        }
    }
}

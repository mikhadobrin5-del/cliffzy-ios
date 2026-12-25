import XCTest

/// TEMPORARY: finds out why "Watch episode 1" did not open the next series. Never fails, only prints.
final class DiagnoseTests: DemoAppTestCase {
    private var started = Date()

    func testA_TapAtOnce() { rounds("at-once", 3, markFirst: false, settled: false) }
    func testB_TapAtOnceMarkFirst() { rounds("at-once+mark", 3, markFirst: true, settled: false) }
    func testC_TapSettled() { rounds("settled", 2, markFirst: false, settled: true) }
    func testD_TapSettledMarkFirst() { rounds("settled+mark", 2, markFirst: true, settled: true) }

    private func say(_ name: String, _ text: String) {
        print("LIVE \(name) \(String(format: "%6.2f", -started.timeIntervalSinceNow)) \(text)")
    }

    private func state(_ next: XCUIElement) -> String {
        let window = app.windows.firstMatch.frame
        let page = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Episode ' AND label CONTAINS ' of '")).firstMatch
        var parts = ["title=\(page.exists ? page.label : "none")", "video=\(video.exists ? "\(video.value ?? "?")" : "none")"]
        if video.exists { parts.append("videoY=\(Int(video.frame.minY))") }
        if next.exists {
            let frame = next.frame
            parts.append("buttonY=\(Int(frame.minY))...\(Int(frame.maxY)) of \(Int(window.height)) hittable=\(next.isHittable)")
        } else {
            parts.append("button=none")
        }
        return parts.joined(separator: " ")
    }

    private func rounds(_ name: String, _ count: Int, markFirst: Bool, settled: Bool) {
        for round in 1...count {
            let label = "\(name)#\(round)"
            launch(clip: 30, ["-CliffzyMarkFirst", markFirst ? "YES" : "NO", "-CliffzyTrace", label])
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
            started = Date()
            let next = button("Watch episode 1")
            say(label, "on episode 40: \(state(next))")
            var last = ""
            while !next.exists, -started.timeIntervalSinceNow < 90 {
                let now = state(next)
                if now != last { say(label, now); last = now }
                usleep(300_000)
            }
            say(label, "button exists: \(state(next))")
            guard next.exists else { continue }
            if settled {
                var before = CGRect.null
                let window = app.windows.firstMatch.frame
                while -started.timeIntervalSinceNow < 90 {
                    let frame = next.frame
                    if frame == before, window.contains(frame) { break }
                    before = frame
                    usleep(300_000)
                }
                say(label, "settled: \(state(next))")
            }
            next.tap()
            say(label, "tapped")
            for _ in 0..<5 {
                say(label, "after: \(state(next))")
                usleep(1_000_000)
            }
            if text("Episode 1 of 32").exists {
                say(label, "OPENED")
                waitForVideo()
                button("Back").tap()
                let again = button("Watch again").waitForExistence(timeout: 10)
                let texts = app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.contains("Watch") || $0.contains("Continue") }
                say(label, "watch again=\(again) buttons=\(texts)")
            } else {
                say(label, "NOT OPENED, second tap")
                if next.exists { next.tap() }
                usleep(3_000_000)
                say(label, "after second tap: \(state(next))")
            }
        }
    }
}

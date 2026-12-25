import XCTest

final class Household: XCTestCase {
    #if targetEnvironment(simulator)
    @MainActor func testSelectAndReturn() {
        let app = XCUIApplication()
        app.launchEnvironment["BB_PAGE"] = "Profiles"
        app.launch()
        let picker = app.staticTexts["Who’s watching?"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        let remote = XCUIRemote.shared
        remote.press(.right)
        XCTAssertTrue(app.buttons["Add Profile"].hasFocus)
        remote.press(.left)
        remote.press(.select)
        XCTAssertTrue(app.buttons["More Info"].waitForExistence(timeout: 20))
        let focused = NSPredicate(format: "hasFocus == true")
        let landed = expectation(for: focused, evaluatedWith: app.buttons["More Info"])
        wait(for: [landed], timeout: 4)
        remote.press(.select)
        XCTAssertTrue(app.buttons["Watchlist"].waitForExistence(timeout: 8))
        remote.press(.menu)
        XCTAssertTrue(app.buttons["More Info"].waitForExistence(timeout: 8))
        remote.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["More Info"].waitForExistence(timeout: 8))
        XCTAssertFalse(picker.exists)
    }
    @MainActor func testPlaybackControls() async throws {
        // Optional isolated media fixture, never consult an account or a provider.
        let feed = "http://127.0.0.1:18525/library.json"
        guard let (data, _) = try? await URLSession.shared.data(from: URL(string: feed)!),
              let rows = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = rows["items"] as? [[String: Any]], !items.isEmpty,
              items.allSatisfy({ ($0["url"] as? String)?.hasPrefix("http://127.0.0.1:18525/") == true }) else {
            throw XCTSkip("No local TV playback fixture")
        }
        let app = XCUIApplication()
        app.launchEnvironment = ["BB_PAGE":"Home", "BB_QA":feed]
        app.launch()
        let play = app.buttons["Play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        XCTAssertTrue(play.hasFocus)
        let remote = XCUIRemote.shared
        remote.press(.select)
        try await Task.sleep(for: .seconds(2))
        remote.press(.playPause)
        try await Task.sleep(for: .seconds(1))
        remote.press(.up)
        try await Task.sleep(for: .seconds(1))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Player"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(app.descendants(matching: .any)["Start Over"].waitForExistence(timeout: 3))
        remote.press(.playPause)
    }
    #endif
}

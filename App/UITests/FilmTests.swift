import XCTest

/// Walks through the app for tools/film.sh, which records the screen and moves the simulated GPS.
/// Prints "FILM <scene> <time>" so captions can be placed.
final class FilmTests: XCTestCase {
    @MainActor
    func testFilm() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "film", "-AppleLocale", "en_IN"]
        app.launch()

        XCTAssertTrue(app.buttons["Agree and Continue"].waitForExistence(timeout: 20))
        scene("terms", 4)
        app.buttons["Agree and Continue"].tap()
        scene("welcome", 4)
        app.buttons["Try Without a Bike"].tap()
        scene("home", 4)

        app.buttons["Where To?"].tap()
        scene("search", 3)
        // A place Apple does not list: point at it.
        if tap(app, startingWith: "Choose on the Map") {
            scene("pick", 5)
            still("pick")
            app.windows.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.58, dy: 0.42)).tap()
            pause(2)
            still("pin")
            let go = app.buttons["Get Directions"]
            if go.exists, go.isEnabled { go.tap() } else { app.buttons["Cancel"].tap() }
            if app.buttons["Start"].waitForExistence(timeout: 40) {
                scene("picked", 5)
                app.navigationBars.buttons.firstMatch.tap()
                pause(2)
            }
        }
        scene("type", 1)
        let field = app.searchFields.firstMatch
        field.tap()
        field.typeText("H")
        pause(1.5)
        // iOS may cover the keys with a tip about typing in two languages.
        let tip = app.buttons["Continue"].firstMatch
        if tip.exists, tip.isHittable { tip.tap(); pause(1) }
        field.typeText("aji Ali Dargah")
        let result = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Haji Ali Dargah'")).firstMatch
        if result.waitForExistence(timeout: 20) {
            pause(2)
            result.tap()
        } else {
            field.typeText("\n") // suggestions are late sometimes; search instead
        }
        let start = app.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 40))
        scene("route", 6)
        start.tap()
        scene("ride", 80)
        // film.sh takes the GPS away about now. The dash must say so by itself.
        let lost = app.staticTexts["No GPS Signal"]
        if lost.waitForExistence(timeout: 90) { scene("lost", 7) }
        _ = lost.waitForNonExistence(timeout: 40)
        scene("back", 6)
        app.buttons["End"].tap()

        app.tabBars.buttons["Trips"].tap()
        scene("trips", 3)
        app.staticTexts["Sample Loop"].firstMatch.tap()
        scene("trip", 7)
        app.swipeUp()
        pause(4)
        app.tabBars.buttons["Garage"].tap()
        scene("garage", 5)
        if tap(app, startingWith: "Add Reminder") {
            pause(1.5)
            if tap(app, startingWith: "Choose from the Manual") {
                pause(2)
                _ = tap(app, startingWith: "Service and Oil Change")
                scene("schedule", 4)
            }
            app.buttons["Cancel"].firstMatch.tap()
            pause(1)
        }
        app.swipeUp(); app.swipeUp()
        if tap(app, startingWith: "Specifications") { pause(1); app.swipeUp() }
        scene("specs", 4)
        app.tabBars.buttons["Ride"].tap()
        app.buttons["Settings"].tap()
        scene("settings", 2)
        app.buttons["Handlebar Shortcuts"].tap()
        scene("handlebar", 2)
        for (button, action) in [("Up", "Go to Nearest Fuel"), ("Down", "Mark This Spot")] where tap(app, startingWith: button) {
            pause(1.5)
            _ = tap(app, startingWith: action)
            pause(1.5)
        }
        scene("chosen", 4)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Privacy"].tap()
        scene("privacy", 5)
        scene("end", 0)
    }

    /// Optional steps must not end the film.
    private func tap(_ app: XCUIApplication, startingWith text: String) -> Bool {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
        guard button.waitForExistence(timeout: 5), button.isHittable else { print("FILM-SKIP \(text)"); return false }
        button.tap()
        return true
    }

    private func scene(_ name: String, _ seconds: Double) {
        print("FILM \(name) \(Date().timeIntervalSince1970)")
        pause(seconds)
    }
    /// The recorder sometimes skips busy screens. A test in the simulator can write to the Mac's own /tmp, where film.sh picks these up.
    private func still(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/film-\(name).png"))
    }
    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }
}

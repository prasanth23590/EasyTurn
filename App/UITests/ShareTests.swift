import CoreLocation
import XCTest

/// Shares a Google Maps link through the real iOS share sheet and expects a route in the app.
final class ShareTests: XCTestCase {
    @MainActor
    func testSharedPlaceBecomesARoute() throws {
        continueAfterFailure = false
        XCUIDevice.shared.location = XCUILocation(location: .init(latitude: 18.9388, longitude: 72.8354))
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments = ["-demo", "share"]
        app.launch()
        app.buttons["Share Test Place"].tap()

        let target = app.cells["EasyTurn"].firstMatch
        if !target.waitForExistence(timeout: 15) { print("UITEST sheet:", app.debugDescription) }
        capture("30-share-sheet")
        target.tap()

        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 10) { capture("31-location-permission"); allow.tap() }
        let start = app.buttons["Start"]
        let found = start.waitForExistence(timeout: 25)
        capture("32-shared-route")
        if !found { print("UITEST app:", app.debugDescription) }
        XCTAssertTrue(found)
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

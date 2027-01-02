import XCTest

final class AcceptanceSurfaceTests: XCTestCase {
    private func e(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }
    private func checkReach(_ app: XCUIApplication, _ item: XCUIElement) {
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Missing \(item)")
        for _ in 0..<3 where !item.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(item.isHittable, "Control is not reachable: \(item)")
    }
    private func launch(_ scenario: String, _ appearance: String, _ text: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting","-uiScenario",scenario,"-uiAppearance",appearance,"-uiTextSize",text]
        app.launch()
        return app
    }
    func testThemesAndTextSizesWithActualHomeAndProfileControls() throws {
        for (appearance, text) in [("light","default"),("dark","large")] {
            XCUIDevice.shared.orientation = .portrait
            let app = launch("Home_loaded", appearance, text)
            XCTAssertTrue(e(app,AID.Home.root).waitForExistence(timeout: 5))
            checkReach(app,e(app,AID.Home.movementOption + ".squat.Record"))
            checkReach(app,e(app,AID.Home.movementOption + ".squat.Upload"))
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "SyntheticHome-\(appearance)-\(text)"
            screenshot.lifetime = .keepAlways
            add(screenshot)
            app.terminate()
            let profile = launch("Profile_loaded", appearance, text)
            XCTAssertTrue(e(profile,AID.Profile.root).waitForExistence(timeout: 5))
            checkReach(profile,e(profile,"Profile.EditBiometricsButton"))
            e(profile,"Profile.EditBiometricsButton").tap()
            XCTAssertTrue(e(profile,"DataInputScreen").waitForExistence(timeout: 5))
            XCTAssertTrue(profile.buttons["Close"].waitForExistence(timeout: 5))
            XCTAssertTrue(profile.buttons["Close"].isHittable)
            profile.buttons["Close"].tap()
            profile.terminate()
        }
    }
    func testLandscapeActualHomeAndReview() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch("Home_loaded","light","default")
        XCTAssertTrue(e(app,AID.Home.root).waitForExistence(timeout: 5))
        let win = app.windows.firstMatch.frame
        XCTAssertGreaterThan(win.width,win.height, "Expected landscape")
        checkReach(app,e(app,AID.Home.movementOption + ".squat.Record"))
        checkReach(app,e(app,AID.Home.movementOption + ".squat.Upload"))
        app.terminate()
        let review = launch("VideoReview_overview_collapsed","dark","default")
        XCTAssertTrue(e(review,AID.VideoReview.root).waitForExistence(timeout: 5))
        XCTAssertTrue(e(review,AID.VideoReview.playPauseButton).isHittable)
        XCTAssertTrue(e(review,AID.VideoReview.detailsButton).isHittable)
        XCTAssertTrue(e(review,AID.VideoReview.closeButton).isHittable)
        e(review,AID.VideoReview.detailsButton).tap()
        XCTAssertTrue(e(review,AID.ReviewDetails.root).waitForExistence(timeout: 5))
        let watch = review.buttons["Watch rep 2"]
        checkReach(review,watch)
        watch.tap()
        XCTAssertTrue(e(review,AID.ReviewDetails.root).waitForNonExistence(timeout: 5))
        XCTAssertTrue(e(review,AID.VideoReview.closeButton).isHittable)
        review.terminate()
    }
}

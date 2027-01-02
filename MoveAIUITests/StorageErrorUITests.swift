import XCTest

final class StorageErrorUITests: XCTestCase {
    @MainActor
    func testRetrySavesThePendingClipAfterAcknowledgingTheWarning() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "-uiScenario", "SessionHistory_empty", "-uiRetryableSave", "-uiDisableAnimations"]
        app.launch()
        let retry = app.buttons["StorageError.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["StorageError.pendingClip"].label.contains("Squat"))
        app.buttons["StorageError.dismiss"].tap()
        XCTAssertTrue(retry.isHittable)
        XCTAssertFalse(app.staticTexts["StorageError.message"].exists)
        retry.tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["StorageError.pendingClip"].exists)
        XCTAssertFalse(app.staticTexts["StorageError.message"].exists)
    }

    func testStorageErrorVisibleOnEveryRelevantScreen() throws {
        for scenario in ["Home_loaded", "SessionHistory_loaded", "VideoReview_overview_collapsed", "VideoReview_overview_medium"] {
            let app = XCUIApplication()
            app.launchArguments = ["--uitesting", "-uiScenario", scenario, "-uiStorageError", "-uiDisableAnimations"]
            app.launch()
            let notice = app.staticTexts["StorageError.message"]
            XCTAssertTrue(notice.waitForExistence(timeout: 5), scenario)
            XCTAssertTrue(notice.isHittable, scenario)
            XCTAssertTrue(notice.label.contains("couldn't be saved"), scenario)
            XCTAssertEqual(app.staticTexts.matching(identifier: "StorageError.message").count, 1, scenario)
            let dismiss = app.buttons["StorageError.dismiss"]
            XCTAssertTrue(dismiss.isHittable, scenario)
            dismiss.tap()
            XCTAssertTrue(notice.waitForNonExistence(timeout: 3), scenario)
            app.terminate()
        }
    }

    func testStorageErrorSurvivesMovingIntoAndOutOfDetails() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "-uiScenario", "VideoReview_overview_collapsed", "-uiStorageError", "-uiDisableAnimations"]
        app.launch()
        let notice = app.staticTexts["StorageError.message"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        app.descendants(matching: .any)[AID.VideoReview.detailsButton].tap()
        XCTAssertTrue(app.descendants(matching: .any)[AID.ReviewDetails.root].waitForExistence(timeout: 5))
        XCTAssertTrue(notice.isHittable)
        XCTAssertEqual(app.staticTexts.matching(identifier: "StorageError.message").count, 1)

        // The user can close Details without pressing OK: the warning must survive.
        let watch = app.buttons["Watch rep 2"]
        XCTAssertTrue(watch.waitForExistence(timeout: 5))
        watch.tap()
        XCTAssertTrue(app.descendants(matching: .any)[AID.ReviewDetails.root].waitForNonExistence(timeout: 5))
        XCTAssertTrue(notice.isHittable)
        app.buttons["StorageError.dismiss"].tap()
        XCTAssertTrue(notice.waitForNonExistence(timeout: 3))
    }
}

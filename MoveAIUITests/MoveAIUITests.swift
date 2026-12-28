//
//  MoveAIUITests.swift
//  MoveAIUITests
//
//  High-level end-to-end navigation and flow smoke tests for the production shell.
//

import XCTest

final class MoveAIUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait

        app = XCUIApplication()
        app.launchArguments = ["--uitesting"]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)
    }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func tapTab(_ rawName: String, label: String) {
        let byId = element("\(AID.MainTabBar.button).\(rawName)")
        if byId.waitForExistence(timeout: 3) {
            byId.tap()
            return
        }
        let byLabel = app.buttons[label]
        XCTAssertTrue(byLabel.waitForExistence(timeout: 3), "Tab '\(label)' should exist")
        byLabel.tap()
    }

    func testLaunchesIntoMainTabView() throws {
        XCTAssertTrue(
            element(AID.MainTabBar.root).waitForExistence(timeout: 5),
            "Main tab bar should exist"
        )

        XCTAssertTrue(
            element(AID.Home.root).waitForExistence(timeout: 5),
            "Home view should exist"
        )

        XCTAssertTrue(
            app.navigationBars["MoveAI"].exists,
            "Home navigation bar title should be visible"
        )
    }

    func testMainTabNavigation() throws {
        XCTAssertTrue(
            element(AID.MainTabBar.root).waitForExistence(timeout: 5),
            "Main tab bar should exist"
        )

        tapTab("history", label: "Sessions")
        XCTAssertTrue(
            app.navigationBars["Session History"].waitForExistence(timeout: 5),
            "Should switch to Session History tab"
        )

        tapTab("trends", label: "Trends")
        XCTAssertTrue(
            app.navigationBars["Trends"].waitForExistence(timeout: 5),
            "Should switch to Trends tab"
        )

        tapTab("profile", label: "Profile")
        XCTAssertTrue(
            app.navigationBars["Profile"].waitForExistence(timeout: 5),
            "Should switch to Profile tab"
        )

        tapTab("home", label: "Train")
        XCTAssertTrue(
            app.navigationBars["MoveAI"].waitForExistence(timeout: 5),
            "Should switch back to Train/Home tab"
        )
    }

    func testInteractiveModalAndFilterNavigation() throws {
        // 1. Home -> Muay Thai Configure sheet -> Cancel
        let configureButton = element("Home.Movement.muay_thai.Configure")
        XCTAssertTrue(configureButton.waitForExistence(timeout: 5), "Muay Thai Configure button must exist on Home")
        configureButton.tap()

        XCTAssertTrue(
            element(AID.MuayThai.root).waitForExistence(timeout: 5),
            "Muay Thai technique selection sheet should open"
        )
        let cancelMuayThai = app.buttons["Cancel"]
        XCTAssertTrue(cancelMuayThai.waitForExistence(timeout: 3), "Cancel button must exist in Muay Thai sheet")
        cancelMuayThai.tap()

        // 2. Trends -> Switch movement filter pills
        tapTab("trends", label: "Trends")
        XCTAssertTrue(app.navigationBars["Trends"].waitForExistence(timeout: 5))

        let muayThaiFilter = app.buttons["Muay Thai"]
        XCTAssertTrue(muayThaiFilter.waitForExistence(timeout: 3), "Muay Thai filter chip should exist on Trends")
        muayThaiFilter.tap()

        let runningFilter = app.buttons["Running"]
        XCTAssertTrue(runningFilter.waitForExistence(timeout: 3), "Running filter chip should exist on Trends")
        runningFilter.tap()

        // 3. Profile -> Edit Profile sheet -> Cancel
        tapTab("profile", label: "Profile")
        XCTAssertTrue(app.navigationBars["Profile"].waitForExistence(timeout: 5))

        let editButton = element("Profile.EditBiometricsButton")
        XCTAssertTrue(editButton.waitForExistence(timeout: 3), "Edit biometrics button must exist on Profile")
        editButton.tap()

        XCTAssertTrue(
            app.navigationBars["Edit Profile"].waitForExistence(timeout: 5),
            "Edit Profile sheet should open"
        )
        let cancelEdit = app.buttons["Cancel"]
        XCTAssertTrue(cancelEdit.waitForExistence(timeout: 3), "Cancel button must exist in Edit Profile sheet")
        cancelEdit.tap()
    }
}

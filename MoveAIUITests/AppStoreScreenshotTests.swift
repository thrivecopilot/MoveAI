//
//  AppStoreScreenshotTests.swift
//  MoveAIUITests
//
//  Deterministic App Store marketing screenshot suite capturing the 5 hero
//  Dark Mode screens via ScenarioRouter.
//

import XCTest

final class AppStoreScreenshotTests: XCTestCase {
    private struct HeroShot {
        let name: String
        let scenario: String
    }

    private let heroShots: [HeroShot] = [
        HeroShot(name: "01_Home", scenario: "Home_loaded"),
        HeroShot(name: "02_VideoReview_Overview", scenario: "VideoReview_overview_expanded"),
        HeroShot(name: "03_Trends_Insights", scenario: "Trends_squat_focus"),
        HeroShot(name: "04_MuayThai_Setup", scenario: "MuayThai_techniqueSelection"),
        HeroShot(name: "05_Profile_Telemetry", scenario: "Profile_loaded")
    ]

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    func testCaptureAppStoreHeroScreenshots() throws {
        for shot in heroShots {
            capture(shot)
        }
    }

    private func capture(_ shot: HeroShot) {
        autoreleasepool {
            let app = launch(scenario: shot.scenario)
            let rootIdentifier = "ScenarioRoot_\(shot.scenario)"
            let rootElement = app.descendants(matching: .any)
                .matching(identifier: rootIdentifier)
                .firstMatch

            XCTAssertTrue(
                rootElement.waitForExistence(timeout: 8),
                "Expected App Store scenario root not found: \(rootIdentifier)"
            )

            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = shot.name
            let keepOnSuccess = ProcessInfo.processInfo.environment["MOVEAI_KEEP_UI_SCREENSHOTS"] == "1"
            attachment.lifetime = keepOnSuccess ? .keepAlways : .deleteOnSuccess
            add(attachment)

            app.terminate()
        }
    }

    private func launch(scenario: String) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait

        let app = XCUIApplication()
        app.launchArguments = [
            "--uitesting",
            "-uiScenario", scenario,
            "-uiAppearance", "dark",
            "-uiTextSize", "default",
            "-uiDisableAnimations"
        ]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)
        return app
    }
}

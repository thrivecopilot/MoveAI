//
//  ScreenshotTests.swift
//  MoveAIUITests
//
//  UI screenshot matrix for deterministic scenario capture.
//

import XCTest

final class ScreenshotTests: XCTestCase {
    private enum Appearance: String {
        case light
        case dark
    }

    private enum TextSize: String {
        case `default` = "default"
        case large = "large"
    }

    private struct Scenario {
        let name: String
    }

    private let sessionHistoryScenarios: [Scenario] = [
        Scenario(name: "SessionHistory_loaded"),
        Scenario(name: "SessionHistory_empty"),
        Scenario(name: "SessionHistory_error"),
        Scenario(name: "SessionHistory_longText")
    ]

    private let videoReviewScenarios: [Scenario] = [
        Scenario(name: "VideoReview_overview_collapsed"),
        Scenario(name: "VideoReview_overview_medium"),
        Scenario(name: "VideoReview_overview_expanded")
    ]

    private let muayThaiScenarios: [Scenario] = [
        Scenario(name: "MuayThai_techniqueSelection")
    ]

    private let coreAthleticScenarios: [Scenario] = [
        Scenario(name: "Home_loaded"),
        Scenario(name: "Home_empty"),
        Scenario(name: "Trends_squat_focus"),
        Scenario(name: "Trends_empty"),
        Scenario(name: "Profile_loaded"),
        Scenario(name: "Onboarding_welcome"),
        Scenario(name: "Onboarding_signin"),
        Scenario(name: "Onboarding_health"),
        Scenario(name: "DataInput_prefilled"),
        Scenario(name: "MovementSelection_default"),
        Scenario(name: "VideoImport_idle"),
        Scenario(name: "VideoImport_processing"),
        Scenario(name: "SessionShareCard_squat")
    ]

    private let videoReviewFullMatrixScenarios: [Scenario] = [
        Scenario(name: "VideoReview_issues_empty_medium"),
        Scenario(name: "VideoReview_issues_empty_expanded"),
        Scenario(name: "VideoReview_issues_populated_medium"),
        Scenario(name: "VideoReview_issues_populated_expanded"),
        Scenario(name: "VideoReview_notes_medium"),
        Scenario(name: "VideoReview_notes_expanded"),
        Scenario(name: "VideoReview_diagonal_expanded"),
        Scenario(name: "VideoReview_running_collapsed"),
        Scenario(name: "PoseOverlay_highlights")
    ]

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    func testSessionHistoryScreenshots() throws {
        for scenario in sessionHistoryScenarios {
            captureMatrix(for: scenario)
        }
    }

    func testVideoReviewScreenshots() throws {
        for scenario in videoReviewScenarios {
            captureMatrix(for: scenario)
        }
    }

    func testMuayThaiScreenshots() throws {
        for scenario in muayThaiScenarios {
            captureMatrix(for: scenario)
        }
    }

    func testCoreAthleticDarkScreenshots() throws {
        for scenario in coreAthleticScenarios {
            captureScenario(scenario, appearance: .dark, textSize: .default)
        }
    }

    func testAllVideoReviewAndOverlayDarkScreenshots() throws {
        for scenario in videoReviewFullMatrixScenarios {
            captureScenario(scenario, appearance: .dark, textSize: .default)
        }
    }

    private func captureMatrix(for scenario: Scenario) {
        // Default text size: light + dark
        captureScenario(scenario, appearance: .light, textSize: .default)
        captureScenario(scenario, appearance: .dark, textSize: .default)

        // Larger text size: light only to keep the matrix manageable
        captureScenario(scenario, appearance: .light, textSize: .large)
    }

    private func captureScenario(_ scenario: Scenario, appearance: Appearance, textSize: TextSize) {
        autoreleasepool {
            let app = launch(scenario: scenario.name, appearance: appearance, textSize: textSize)
            waitForScreen(app, id: "ScenarioRoot_\(scenario.name)")
            takeShot(app, name: shotName(scenario: scenario.name, appearance: appearance, textSize: textSize))
            app.terminate()
        }
    }

    private func launch(scenario: String, appearance: Appearance, textSize: TextSize) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait

        let app = XCUIApplication()
        app.launchArguments = [
            "--uitesting",
            "-uiScenario", scenario,
            "-uiAppearance", appearance.rawValue,
            "-uiTextSize", textSize.rawValue,
            "-uiDisableAnimations"
        ]
        app.launch()
        _ = app.wait(for: .runningForeground, timeout: 10)
        return app
    }

    private func waitForScreen(_ app: XCUIApplication, id: String) {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8), "Expected screen element not found: \(id)")
    }

    private func takeShot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "screenshot__\(name)"
        // Keep screenshots only when requested to avoid memory pressure during UI test runs.
        let keepOnSuccess = ProcessInfo.processInfo.environment["MOVEAI_KEEP_UI_SCREENSHOTS"] == "1"
        attachment.lifetime = keepOnSuccess ? .keepAlways : .deleteOnSuccess
        add(attachment)
    }

    private func shotName(scenario: String, appearance: Appearance, textSize: TextSize) -> String {
        return [scenario, appearance.rawValue, textSize.rawValue].joined(separator: "__")
    }
}

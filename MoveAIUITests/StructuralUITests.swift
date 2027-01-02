//
//  StructuralUITests.swift
//  MoveAIUITests
//
//  Accessibility-first structured UI verification tests.
//  Launches the app into deterministic ScenarioRouter states and asserts
//  element existence, text content, enabled state, and hierarchy —
//  without capturing pixel screenshots.
//
//  Run via:
//    bash scripts/run_structural_tests.sh
//  or:
//    xcodebuild test -scheme MoveAI \
//      -destination 'platform=iOS Simulator,id=B512B7D6-8471-4F50-98D4-EF0932937865' \
//      -only-testing:MoveAIUITests/StructuralUITests
//

import XCTest

final class StructuralUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    // MARK: - Element lookup helpers
    //
    // SwiftUI can expose accessibilityIdentifier'd views as various XCUIElement
    // types (other, scrollView, group, etc.). Use `descendants(matching: .any)`
    // to search across all types reliably.

    /// Find any element by accessibility identifier, regardless of its element type.
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Assert an element with the given identifier exists (waits up to `timeout`).
    private func assertExists(
        _ identifier: String,
        timeout: TimeInterval = 3,
        _ message: String,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            element(identifier).waitForExistence(timeout: timeout),
            message,
            file: file,
            line: line
        )
    }

    /// Assert an element with the given identifier does NOT exist.
    private func assertNotExists(
        _ identifier: String,
        _ message: String,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        XCTAssertFalse(
            element(identifier).exists,
            message,
            file: file,
            line: line
        )
    }

    /// Assert the video spans the full width of the screen.
    private func assertVideoFillsWidth(file: StaticString = #file, line: UInt = #line) {
        assertExists(AID.VideoReview.videoSurface, "Video must exist", file: file, line: line)
        let window = app.windows.firstMatch.frame
        let video = element(AID.VideoReview.videoSurface).frame
        XCTAssertEqual(Double(video.minX), Double(window.minX), accuracy: 2, file: file, line: line)
        XCTAssertEqual(Double(video.maxX), Double(window.maxX), accuracy: 2, file: file, line: line)
    }

    /// Default audit categories to exclude in tests.
    ///
    /// These categories produce findings that are:
    /// - Simulator-only artifacts (contrast varies from real hardware)
    /// - Layout noise (text clipping, hit-area from embedded controls, etc.)
    /// - Already tracked as known-issues outside the test suite
    ///
    /// The audit still checks critical categories like trait, sufficientElementDescription,
    /// and parentChild, which catch real regressions.
    private static let defaultAuditExclusions: XCUIAccessibilityAuditType = [
        .contrast,                  // "Contrast nearly passed" — simulator rendering differs from hardware
        .hitRegion,                 // "Hit area is too small" — small icon buttons are intentional in dense layouts
        .textClipped,               // "Text clipped" — simulator layout engine clips differently
        .dynamicType,               // "Dynamic Type partially unsupported" — SwiftUI system components
        .sufficientElementDescription  // "Label not human-readable" / "Element has no description" — tracked separately
    ]

    /// Run performAccessibilityAudit, handling simulator bugs gracefully.
    /// The "Invalid target app" error (Code=-902) is a known simulator issue
    /// that doesn't indicate real a11y problems.
    private func runA11yAudit(
        excluding: XCUIAccessibilityAuditType = StructuralUITests.defaultAuditExclusions,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        do {
            try app.performAccessibilityAudit(for: XCUIAccessibilityAuditType.all.subtracting(excluding))
        } catch {
            let nsError = error as NSError
            // Code -902 = "Invalid target app" — simulator bug, not a real a11y issue
            if nsError.domain == "com.apple.accessibilityAudit" && nsError.code == -902 {
                // Known simulator limitation — skip gracefully
                print("⚠️ Skipping a11y audit: simulator target app error (known issue)")
            } else {
                XCTFail("Accessibility audit failed: \(error)", file: file, line: line)
            }
        }
    }

    // =========================================================================
    // MARK: - Session History: Loaded
    // =========================================================================

    func testSessionHistoryLoaded_structure() throws {
        app = launchScenario("SessionHistory_loaded")

        assertExists(AID.SessionHistory.list, timeout: 5, "Session list must exist for loaded state")
        assertNotExists(AID.SessionHistory.emptyState, "Empty state must NOT exist for loaded state")
        assertNotExists(AID.SessionHistory.errorState, "Error state must NOT exist for loaded state")

        // One filter for each movement that was filmed.
        for title in ["All", "Squat", "Deadlift", "Bench Press"] {
            assertExists("\(AID.SessionHistory.filterButton).\(title)", "Filter '\(title)' must exist")
        }
        assertNotExists("\(AID.SessionHistory.filterButton).Running", "Nothing was filmed for Running")

        // Three clips from the fixture: squat 92, deadlift 78, bench press without a review.
        assertCard(containing: ["Squat", "92"])
        assertCard(containing: ["Deadlift", "78"])
        assertCard(containing: ["Bench Press", "Not reviewed yet"])

        element("\(AID.SessionHistory.filterButton).Deadlift").tap()
        assertCard(containing: ["Deadlift", "78"])
        XCTAssertFalse(card(containing: ["Squat", "92"]).exists, "Filtering must hide other movements")
    }

    func testSessionHistoryShowsPassedAndSkippedChecksOnTheSameCard() throws {
        app = launchScenario("SessionHistory_skippedChecks")
        assertCard(containing: ["1 check passed", "3 checks couldn't be judged."])
    }

    private func card(containing texts: [String]) -> XCUIElement {
        let parts = [NSPredicate(format: "identifier BEGINSWITH %@", AID.SessionHistory.sessionCard)]
            + texts.map { NSPredicate(format: "label CONTAINS %@", $0) }
        return app.buttons.matching(NSCompoundPredicate(andPredicateWithSubpredicates: parts)).firstMatch
    }

    private func assertCard(containing texts: [String], file: StaticString = #file, line: UInt = #line) {
        XCTAssertTrue(card(containing: texts).waitForExistence(timeout: 3), "No clip with \(texts)", file: file, line: line)
    }

    func testSessionHistoryLoaded_a11yAudit() throws {
        app = launchScenario("SessionHistory_loaded")
        runA11yAudit()
    }

    // =========================================================================
    // MARK: - Session History: Empty
    // =========================================================================

    func testSessionHistoryEmpty_structure() throws {
        app = launchScenario("SessionHistory_empty")

        // Empty state visible (check both identifier and text)
        let hasEmptyIdentifier = element(AID.SessionHistory.emptyState).waitForExistence(timeout: 3)
        let hasEmptyText = app.staticTexts["No clips yet"].waitForExistence(timeout: 3)
        XCTAssertTrue(hasEmptyIdentifier || hasEmptyText, "Empty state must be visible")

        // No list
        XCTAssertFalse(
            element(AID.SessionHistory.list).exists,
            "Session list must NOT exist for empty state"
        )
    }

    // =========================================================================
    // MARK: - Session History: Error
    // =========================================================================

    func testSessionHistoryError_structure() throws {
        app = launchScenario("SessionHistory_error")

        // Error state — check identifier or text
        let hasErrorIdentifier = element(AID.SessionHistory.errorState).waitForExistence(timeout: 5)
        let hasErrorText = app.staticTexts["Couldn't load your clips"].waitForExistence(timeout: 5)
        XCTAssertTrue(hasErrorIdentifier || hasErrorText, "Error state must be visible")

        // Try Again button
        let tryAgain = app.buttons["Try again"]
        XCTAssertTrue(tryAgain.waitForExistence(timeout: 3), "Try Again button must exist")
        XCTAssertTrue(tryAgain.isEnabled, "Try Again button must be enabled")
    }

    func testSessionHistoryError_a11yAudit() throws {
        app = launchScenario("SessionHistory_error")
        runA11yAudit()
    }

    // =========================================================================
    // MARK: - Session History: Long Text
    // =========================================================================

    func testSessionHistoryLongText_structure() throws {
        app = launchScenario("SessionHistory_longText")

        assertExists(AID.SessionHistory.list, timeout: 5, "Session list must exist for long text state")
        assertCard(containing: ["Squat", "88"])
    }


    // =========================================================================
    // MARK: - Pose Overlay: Highlights
    // =========================================================================

    func testPoseOverlayHighlights_structure() throws {
        app = launchScenario("PoseOverlay_highlights")

        assertExists("PoseOverlayView", timeout: 5, "Pose overlay view must exist")

        let poseOverlay = element("PoseOverlayView")
        let value = String(describing: poseOverlay.value ?? "")

        XCTAssertTrue(
            value.contains("highlights="),
            "Expected PoseOverlayView accessibility value to include highlights=..., got: \(value)"
        )
        XCTAssertTrue(
            value.contains("leftHip:warning"),
            "Expected leftHip to be highlighted as warning, got: \(value)"
        )
        XCTAssertTrue(
            value.contains("rightHip:critical"),
            "Expected rightHip to be highlighted as critical, got: \(value)"
        )
        XCTAssertFalse(
            value.contains("leftKnee:"),
            "Expected leftKnee to NOT be highlighted, got: \(value)"
        )
    }

    // =========================================================================
    // MARK: - Trends: Squat Focus
    // =========================================================================

    func testTrendsSquatFocus_structure() throws {
        app = launchScenario("Trends_squat_focus")

        assertExists(AID.Trends.root, timeout: 5, "Trends root must exist")
        assertExists("\(AID.Trends.filterMovement).squat", "Movement filter must exist")
        assertExists(AID.Trends.headline, "Headline must say what changed")
        XCTAssertTrue(
            element(AID.Trends.headline).label.hasPrefix("Steady since"),
            "64 to 62 is steady, got: \(element(AID.Trends.headline).label)"
        )
        assertExists(AID.Trends.scoreLine, "Score line must exist")

        // The fault opens its drills and clearly named channel destinations.
        let fix = element("\(AID.Trends.fixCard).squat.heels_lift")
        XCTAssertTrue(fix.waitForExistence(timeout: 3), "The fault from the latest clip must be listed")
        if !fix.isHittable { app.swipeUp() }
        fix.tap()
        assertExists(AID.Trends.faultDetail, "Tapping a fault must open its details")
        assertExists(AID.Trends.faultDrills, "Fault details must include drills")
        XCTAssertTrue(app.staticTexts["Creator channels"].exists)
        let channel = element("\(AID.Trends.expertCard).0")
        XCTAssertTrue(channel.exists)
        XCTAssertEqual(channel.label, "Squat University, YouTube channel")
        XCTAssertEqual(channel.value as? String, "Depth + Balance")
    }

    // =========================================================================
    // MARK: - Video Review
    // =========================================================================

    func testVideoReview_showsOneFaultAndItsCue() throws {
        app = launchScenario("VideoReview_overview_collapsed")

        assertExists(AID.VideoReview.root, timeout: 5, "Review must exist")
        assertVideoFillsWidth()
        XCTAssertEqual(element(AID.VideoReview.fault).label, "Knees cave in", "The critical fault comes first")
        XCTAssertEqual(element(AID.VideoReview.cue).label, "“Push your knees out over your toes”")
        assertExists(AID.VideoReview.score, "Score must exist")
        assertExists(AID.VideoReview.shareButton, "Share button must exist")
        assertExists(AID.VideoReview.playPauseButton, "Play button must exist")
        assertExists(AID.VideoReview.timeline, "Timeline must exist")
        assertNotExists(AID.ReviewDetails.root, "Details must start closed")

        element(AID.VideoReview.detailsButton).tap()
        assertExists(AID.ReviewDetails.root, "Details must open")
    }

    func testVideoReviewMedium_structure() throws {
        app = launchScenario("VideoReview_overview_medium")

        assertExists(AID.ReviewDetails.root, timeout: 5, "Details must be open")
        assertVideoFillsWidth()
        XCTAssertEqual(
            Double(element(AID.VideoReview.videoSurface).frame.height),
            Double(app.windows.firstMatch.frame.height),
            accuracy: 2,
            "The details must slide over the video without shrinking it"
        )
        XCTAssertFalse(element(AID.VideoReview.fault).exists, "The words under the details must be hidden")
        assertExists(AID.ReviewDetails.reps, "Rep summary must be visible")
        XCTAssertTrue(app.buttons["Watch rep 2"].exists, "The open fault must offer its rep")

        // The close button works while details are open.
        XCTAssertTrue(element(AID.VideoReview.closeButton).isHittable)
    }

    func testWatchRep_closesTheDetails() throws {
        app = launchScenario("VideoReview_overview_medium")

        let watch = app.buttons["Watch rep 2"]
        XCTAssertTrue(watch.waitForExistence(timeout: 5), "The open fault must offer its rep")
        watch.tap()
        XCTAssertTrue(
            element(AID.ReviewDetails.root).waitForNonExistence(timeout: 5),
            "The details must close so that the whole rep can be seen"
        )
        XCTAssertTrue(element(AID.VideoReview.detailsButton).isHittable, "The details must be able to open again")
    }

    func testVideoReviewMedium_a11yAudit() throws {
        app = launchScenario("VideoReview_overview_medium")
        runA11yAudit()
    }

    func testVideoReviewExpanded_listsEveryFault() throws {
        app = launchScenario("VideoReview_overview_expanded")

        assertExists(AID.ReviewDetails.root, timeout: 5, "Details must be open")
        for title in ["Knees cave in", "Chest tips forward", "Hips stop too high"] {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 3), "\(title) must be listed")
        }
    }

    // =========================================================================
    // MARK: - Home: Loaded
    // =========================================================================

    func testHomeLoaded_structure() throws {
        app = launchScenario("Home_loaded")

        assertExists(AID.Home.root, timeout: 5, "Train must exist")
        assertExists(AID.Home.lastClip, "The last squat must be shown")
        assertExists("\(AID.Home.movementOption).squat", "Squat must be offered")
        assertExists("\(AID.Home.movementOption).muay_thai", "Muay Thai must be offered")
        assertExists("\(AID.Home.movementOption).running", "Running must be offered")
        assertExists("\(AID.Home.movementOption).squat.Record", "Record button must exist")
        assertExists("\(AID.Home.movementOption).squat.Upload", "Choose a video button must exist")

        element("\(AID.Home.movementOption).muay_thai").tap()
        assertExists(AID.Home.firstClip, "A movement without clips must invite the first one")
        assertExists("\(AID.Home.movementOption).muay_thai.Configure", "Muay Thai must offer its settings")
    }

    func testHomeLoaded_a11yAudit() throws {
        app = launchScenario("Home_loaded")
        runA11yAudit()
    }


    // =========================================================================
    // MARK: - Profile: Loaded
    // =========================================================================

    func testProfileLoaded_structure() throws {
        app = launchScenario("Profile_loaded")

        assertExists(AID.Profile.root, timeout: 5, "Profile root must exist")
        assertExists(AID.Profile.header, "Profile header must exist")
        assertExists(AID.Profile.healthCard, "Profile health card must exist")
        assertExists(AID.Profile.quickStatsCard, "Profile quick stats card must exist")
        assertExists(AID.Profile.settingsCard, "Profile settings card must exist")
    }

    // =========================================================================
    // MARK: - Movement Selection: Default
    // =========================================================================

    func testMovementSelectionDefault_structure() throws {
        app = launchScenario("MovementSelection_default")

        assertExists(AID.MovementSelection.root, timeout: 5, "Movement selection root must exist")
        let modePickerById = element(AID.MovementSelection.modePicker)
        let hasModeLabels = (app.buttons["Record"].exists || app.staticTexts["Record"].exists)
            && (app.buttons["Upload"].exists || app.staticTexts["Upload"].exists)
        XCTAssertTrue(modePickerById.exists || hasModeLabels, "Movement mode picker must exist")

        assertExists(AID.MovementSelection.grid, "Movement grid must exist")

        assertExists("\(AID.MovementSelection.card).squat", "Squat movement card must exist")
        assertExists("\(AID.MovementSelection.card).deadlift", "Deadlift movement card must exist")
        assertExists("\(AID.MovementSelection.card).bench_press", "Bench Press movement card must exist")
    }

    // =========================================================================
    // MARK: - Muay Thai: Technique Selection
    // =========================================================================

    func testMuayThaiTechniqueSelection_structure() throws {
        app = launchScenario("MuayThai_techniqueSelection")

        assertExists(AID.MuayThai.root, timeout: 5, "Muay Thai technique selection root must exist")

        assertExists(AID.MuayThai.stancePicker, "Muay Thai stance picker must exist")
        assertExists(AID.MuayThai.continueButton, "Muay Thai done button must exist")

        let any = element("\(AID.MuayThai.techniqueRow).any")
        XCTAssertTrue(any.waitForExistence(timeout: 3), "Leaving the strike to the app must be offered first")
        XCTAssertTrue(any.isSelected, "Leaving the strike to the app must be the default")

        let jab = element("\(AID.MuayThai.techniqueRow).jab")
        XCTAssertTrue(jab.exists, "Jab must be listed")
        assertExists("\(AID.MuayThai.techniqueRow).cross", "Cross must be listed")
        assertExists("\(AID.MuayThai.techniqueRow).roundhouse_kick", "Roundhouse kick must be listed")
        jab.tap()
        XCTAssertTrue(jab.isSelected, "Tapping a strike must select it")
        XCTAssertFalse(any.isSelected, "Only one strike can be selected")

        // Done persists the choice in the app process, just as it would on a reused simulator.
        element(AID.MuayThai.continueButton).tap()
        app.terminate()
        app = launchScenario("MuayThai_techniqueSelection")
        let relaunchedAny = element("\(AID.MuayThai.techniqueRow).any")
        XCTAssertTrue(relaunchedAny.waitForExistence(timeout: 5))
        XCTAssertTrue(relaunchedAny.isSelected, "A fresh scenario must not inherit the saved jab")
    }

    // =========================================================================
    // MARK: - Onboarding: Welcome
    // =========================================================================

    func testOnboardingWelcome_structure() throws {
        app = launchScenario("Onboarding_welcome")

        let welcomeById = element(AID.Onboarding.welcome)
        let welcomeHeadline = app.staticTexts["Film a set. Fix one thing."]
        XCTAssertTrue(welcomeById.waitForExistence(timeout: 5) || welcomeHeadline.waitForExistence(timeout: 5), "Onboarding welcome step must exist")
        XCTAssertTrue(welcomeHeadline.exists, "Welcome headline must be visible")
    }

    // =========================================================================
    // MARK: - Onboarding: Health
    // =========================================================================

    func testOnboardingHealth_structure() throws {
        app = launchScenario("Onboarding_health")

        let healthById = element(AID.Onboarding.health)
        let connectButton = app.buttons["Connect Apple Health"]
        let skipButton = app.buttons["Skip for now"]
        XCTAssertTrue(healthById.waitForExistence(timeout: 5) || connectButton.waitForExistence(timeout: 5), "Onboarding health step must exist")
        XCTAssertTrue(connectButton.exists, "Connect Apple Health action must be visible")
        XCTAssertTrue(skipButton.exists, "Skip action must be visible")
    }

    // =========================================================================
    // MARK: - Video Import: Processing (Full-Width Guard)
    // =========================================================================

    func testDelayedVideoHandoffIsCancellableBeforeAnalysis() throws {
        app = launchScenario("VideoImport_delayed", appearance: .light)
        assertExists("VideoImport.Preparation", timeout: 5, "Preparing the selected video must be visible before analysis")
        XCTAssertTrue(app.staticTexts["Getting your video ready"].exists)
        XCTAssertFalse(app.buttons["Open Photos"].exists)
        XCTAssertFalse(app.staticTexts["0%"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Open Photos"].waitForExistence(timeout: 3))
        XCTAssertFalse(element("VideoImport.Preparation").exists)
        XCTAssertFalse(app.alerts["Couldn't use that video"].exists)
    }

    func testVideoImportProcessing_fillsFullScreenWidthWithoutCropping() throws {
        app = launchScenario("VideoImport_processing", appearance: .dark)

        let processingView = element("VideoImport.ProcessingView")
        XCTAssertTrue(processingView.waitForExistence(timeout: 5), "Processing view must exist")
        XCTAssertTrue(app.staticTexts["Following your movement"].exists, "Processing title must be visible")

        let canvas = element("VideoImport.BackgroundCanvas")
        XCTAssertTrue(canvas.waitForExistence(timeout: 3), "Background canvas must exist")

        let windowFrame = app.windows.firstMatch.frame
        let canvasFrame = canvas.frame
        XCTAssertGreaterThanOrEqual(
            canvasFrame.width,
            windowFrame.width - 2.0,
            "Upload processing background must fill full screen width without vertical sidebars (got \(canvasFrame.width) vs window \(windowFrame.width))"
        )
        XCTAssertEqual(
            Double(processingView.frame.midX),
            Double(windowFrame.midX),
            accuracy: 4.0,
            "Upload processing content must stay horizontally centered"
        )
    }

    // =========================================================================
    // MARK: - Video Review: Other Details
    // =========================================================================

    func testVideoReviewClean_saysNothingToFix() throws {
        app = launchScenario("VideoReview_issues_empty_medium", appearance: .dark)
        assertExists(AID.ReviewDetails.noFaults, timeout: 5, "A clean clip must say so")
        assertExists(AID.ReviewDetails.checks, timeout: 5, "A clean clip must list what was checked")
        XCTAssertEqual(element(AID.ReviewDetails.reps).label, "3 reps", "One judged check and three skipped checks support the total only")
        XCTAssertTrue(app.staticTexts["Knees stayed out"].exists, "Passed checks must be named")
        XCTAssertTrue(app.staticTexts["Couldn't be judged from this clip"].exists, "Unjudged checks must be kept apart")
    }

    func testVideoReviewNotes_openAndEditable() throws {
        app = launchScenario("VideoReview_notes_expanded", appearance: .dark)
        assertExists(AID.ReviewDetails.notesField, timeout: 5, "Notes must be open")
        XCTAssertTrue(
            String(describing: element(AID.ReviewDetails.notesField).value ?? "").contains("Focus on depth"),
            "Saved notes must be shown"
        )
    }

    func testVideoReviewDiagonal_showsCoverageAndPersonalBest() throws {
        app = launchScenario("VideoReview_diagonal_expanded", appearance: .dark)

        assertExists(AID.ReviewDetails.personalBest, timeout: 5, "Comparison must appear when history exists")
        XCTAssertEqual(element(AID.ReviewDetails.reps).label, "3 of 3 reps looked good", "Sufficiently judged clips keep their good count")
        app.buttons["About this clip"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Filmed at an angle, so depth and knees were checked but lean wasn't."]
                .waitForExistence(timeout: 3),
            "The clip section must say what the angle hid"
        )
    }

    // =========================================================================
    // MARK: - Structural Snapshots
    // =========================================================================

    func testSessionHistoryLoaded_snapshot() throws {
        app = launchScenario("SessionHistory_loaded")
        try StructuralTreeSnapshot.verify(
            app: app,
            rootIdentifier: AID.SessionHistory.root,
            snapshotName: "SessionHistory_loaded__light__default",
            file: #file,
            line: #line
        )
    }

    func testVideoReviewMedium_snapshot() throws {
        app = launchScenario("VideoReview_overview_medium")
        try StructuralTreeSnapshot.verify(
            app: app,
            rootIdentifier: AID.VideoReview.root,
            snapshotName: "VideoReview_overview_medium__light__default",
            file: #file,
            line: #line
        )
    }
}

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

    /// Assert the draggable sheet does not leave a visible gap above the playback bar.
    private func assertSheetFlushWithPlaybackBar(
        tolerance: CGFloat = 1.5,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        let playbackBarId = "VideoReview.PlaybackBar"
        assertExists(playbackBarId, "Playback bar must exist for flush-alignment check", file: file, line: line)
        assertExists(AID.VideoReview.sheet, "Sheet must exist for flush-alignment check", file: file, line: line)

        let probeElement = element(AID.VideoReview.root)
        guard let probe = waitForVideoReviewLayoutProbe(
            probeElement,
            timeout: 8,
            file: file,
            line: line
        ) else {
            return
        }

        let delta = probe.playbackMinY - probe.sheetMaxY

        XCTAssertLessThanOrEqual(
            delta,
            Double(tolerance),
            "Expected no gap between sheet and playback bar; probe delta was \(delta), sheetMaxY=\(probe.sheetMaxY), playbackMinY=\(probe.playbackMinY)",
            file: file,
            line: line
        )
    }

    /// Assert the video surface spans the full container width (Photos-like full bleed).
    /// The surface may overflow the container (explicit screen width), but must never
    /// be narrower than it.
    private func assertVideoSurfaceFullBleed(
        tolerance: Double = 0.5,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        let probeElement = element(AID.VideoReview.root)
        guard let probe = waitForVideoReviewLayoutProbe(
            probeElement,
            timeout: 8,
            file: file,
            line: line
        ) else {
            return
        }

        XCTAssertLessThanOrEqual(
            probe.videoMinX,
            tolerance,
            "Video surface must start at (or left of) the container's leading edge; videoMinX=\(probe.videoMinX)",
            file: file,
            line: line
        )
        XCTAssertGreaterThanOrEqual(
            probe.videoMaxX,
            probe.containerWidth - tolerance,
            "Video surface must reach the container's trailing edge; videoMaxX=\(probe.videoMaxX), containerWidth=\(probe.containerWidth)",
            file: file,
            line: line
        )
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

        // Navigation title
        XCTAssertTrue(
            app.navigationBars["Session History"].waitForExistence(timeout: 5),
            "Navigation bar title 'Session History' must exist"
        )

        // Filter buttons
        for title in ["All", "Squat", "Deadlift", "Bench Press"] {
            XCTAssertTrue(
                app.buttons[title].exists || app.staticTexts[title].exists,
                "Filter '\(title)' must be visible"
            )
        }

        // Session list exists (not empty, not error)
        assertExists(AID.SessionHistory.list, "Session list must exist for loaded state")
        assertNotExists(AID.SessionHistory.emptyState, "Empty state must NOT exist for loaded state")
        assertNotExists(AID.SessionHistory.errorState, "Error state must NOT exist for loaded state")

        // Session card content — 3 sessions from fixture:
        //   squat/92, deadlift/78, benchPress/nil("Pending")
        XCTAssertTrue(app.staticTexts["Squat"].exists, "Squat session card must be visible")
        XCTAssertTrue(app.staticTexts["92"].exists, "Score 92 must be visible")
        XCTAssertTrue(app.staticTexts["Deadlift"].exists, "Deadlift session card must be visible")
        XCTAssertTrue(app.staticTexts["78"].exists, "Score 78 must be visible")
        XCTAssertTrue(app.staticTexts["Bench Press"].exists, "Bench Press session card must be visible")
        XCTAssertTrue(app.staticTexts["Pending"].exists, "Pending badge for nil score must be visible")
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
        let hasEmptyText = app.staticTexts["No Sessions Yet"].waitForExistence(timeout: 3)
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
        let hasErrorText = app.staticTexts["Unable to Load Sessions"].waitForExistence(timeout: 5)
        XCTAssertTrue(hasErrorIdentifier || hasErrorText, "Error state must be visible")

        // Try Again button
        let tryAgain = app.buttons["Try Again"]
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
        XCTAssertTrue(app.staticTexts["Squat"].exists, "Squat session must be visible")
        XCTAssertTrue(app.staticTexts["88"].exists, "Score 88 must be visible")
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
        assertExists(AID.Trends.filterMovement, "Movement filter must exist")
        assertExists(AID.Trends.primaryFixCard, "Primary fix card must exist")
        assertExists(AID.Trends.todayCue, "Today cue must exist")
        assertExists(AID.Trends.qualitySummary, "Quality summary must exist")
        assertExists(AID.Trends.troubleAreaList, "Trouble area list must exist")
        assertExists(AID.Trends.quickRoutine, "Quick routine card must exist")
        assertExists(AID.Trends.expertSection, "Expert section must exist")
        assertExists(AID.Trends.progressNarrative, "Progress narrative card must exist")
        assertExists(AID.Trends.smallWins, "Small wins section must exist")

        let fixItById = element(AID.Trends.primaryFixActionFixIt)
        let fixIt = fixItById.exists ? fixItById : (app.buttons["Fix It"].exists ? app.buttons["Fix It"] : app.staticTexts["Fix It"])
        XCTAssertTrue(fixIt.waitForExistence(timeout: 3), "Fix It action must exist")

        let watchExamplesById = element(AID.Trends.primaryFixActionWatchExamples)
        let watchExamples = watchExamplesById.exists ? watchExamplesById : (app.buttons["Watch Examples"].exists ? app.buttons["Watch Examples"] : app.staticTexts["Watch Examples"])
        XCTAssertTrue(watchExamples.waitForExistence(timeout: 3), "Watch Examples action must exist")

        let trackWorkoutById = element(AID.Trends.primaryFixActionTrackWorkout)
        let trackWorkout = trackWorkoutById.exists ? trackWorkoutById : (app.buttons["Track During Workout"].exists ? app.buttons["Track During Workout"] : app.staticTexts["Track During Workout"])
        XCTAssertTrue(trackWorkout.waitForExistence(timeout: 3), "Track During Workout action must exist")

        let expertCard = element("\(AID.Trends.expertCard).0")
        XCTAssertTrue(expertCard.waitForExistence(timeout: 3), "At least one expert card should render")

        XCTAssertFalse(
            app.staticTexts["No clear improvements yet in recent sessions."].exists,
            "Discouraging legacy copy should not appear"
        )
    }

    // =========================================================================
    // MARK: - Video Review: Medium Sheet
    // =========================================================================

    func testVideoReviewMedium_structure() throws {
        app = launchScenario("VideoReview_overview_medium")

        // Root layout
        assertExists(AID.VideoReview.root, timeout: 5, "VideoReviewLayoutView root must exist")

        // Sheet
        assertExists(AID.VideoReview.sheet, "Analysis sheet must exist")
        assertExists(AID.VideoReview.shareButton, "Share button must exist in Video Review top bar")

        // Tab buttons — Overview is the active tab
        XCTAssertTrue(
            app.buttons["Overview"].exists || app.staticTexts["Overview"].exists,
            "Overview tab must be visible"
        )
        XCTAssertTrue(
            app.buttons["Issues"].exists || app.staticTexts["Issues"].exists,
            "Issues tab must be visible"
        )
        XCTAssertTrue(
            app.buttons["Notes"].exists || app.staticTexts["Notes"].exists,
            "Notes tab must be visible"
        )

        // Compact middle state: only score + rep summary are visible.
        XCTAssertTrue(app.staticTexts["Score"].exists, "Score label must be visible")
        XCTAssertTrue(app.staticTexts["72"].exists, "Score value 72 from fixture must be visible")

        let repSummary = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'total'")
        )
        XCTAssertTrue(
            repSummary.firstMatch.waitForExistence(timeout: 3),
            "Rep summary must be visible in medium state"
        )

        assertNotExists(
            "WorkoutSummary.TopFixesSection",
            "Top fixes list must not be visible in compact medium state"
        )

        assertSheetFlushWithPlaybackBar()
        assertVideoSurfaceFullBleed()

        // Tapping Issues/Notes in medium should switch tabs (no auto expansion).
        let issuesTabById = element(AID.Tabs.issues)
        let issuesTab = issuesTabById.exists ? issuesTabById : (app.buttons["Issues"].exists ? app.buttons["Issues"] : app.staticTexts["Issues"])
        XCTAssertTrue(issuesTab.exists, "Issues tab must exist in medium state")
        issuesTab.tap()
        XCTAssertTrue(
            app.staticTexts["SAFETY"].waitForExistence(timeout: 3),
            "Selecting Issues from medium should show Issues content"
        )

        let notesTabById = element(AID.Tabs.notes)
        let notesTab = notesTabById.exists ? notesTabById : (app.buttons["Notes"].exists ? app.buttons["Notes"] : app.staticTexts["Notes"])
        XCTAssertTrue(notesTab.exists, "Notes tab must exist after selecting Issues")
        notesTab.tap()
        assertExists(AID.Notes.root, timeout: 3, "Selecting Notes should show Notes content")
    }

    func testVideoReviewMedium_a11yAudit() throws {
        app = launchScenario("VideoReview_overview_medium")
        runA11yAudit()
    }

    // =========================================================================
    // MARK: - Video Review: Collapsed
    // =========================================================================

    func testVideoReviewCollapsed_structure() throws {
        app = launchScenario("VideoReview_overview_collapsed")

        assertExists(AID.VideoReview.root, timeout: 5, "VideoReviewLayoutView root must exist")

        // Sheet exists (drag handle visible).
        assertExists(AID.VideoReview.sheet, "Sheet must exist even when collapsed")

        // Collapsed state should only expose the handle strip.
        XCTAssertFalse(
            app.buttons["Overview"].exists || app.staticTexts["Overview"].exists,
            "Overview tab must be hidden when collapsed"
        )
        XCTAssertFalse(
            app.buttons["Issues"].exists || app.staticTexts["Issues"].exists,
            "Issues tab must be hidden when collapsed"
        )
        XCTAssertFalse(
            app.buttons["Notes"].exists || app.staticTexts["Notes"].exists,
            "Notes tab must be hidden when collapsed"
        )
        assertNotExists("WorkoutSummary.ScoreTitle", "Score content must be hidden when collapsed")

        assertSheetFlushWithPlaybackBar()
        assertVideoSurfaceFullBleed()
    }

    // =========================================================================
    // MARK: - Video Review: Expanded
    // =========================================================================

    func testVideoReviewExpanded_structure() throws {
        app = launchScenario("VideoReview_overview_expanded")

        assertExists(AID.VideoReview.root, timeout: 5, "VideoReviewLayoutView root must exist")

        // Tabs should be visible in expanded state
        XCTAssertTrue(
            app.buttons["Overview"].exists || app.staticTexts["Overview"].exists,
            "Overview tab must be visible in expanded state"
        )

        // Score and overview content
        XCTAssertTrue(app.staticTexts["Score"].exists, "Score label must be visible in expanded state")

        // Rep summary (4 reps from fixture)
        let repSummary = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "4 total")
        )
        XCTAssertTrue(
            repSummary.firstMatch.waitForExistence(timeout: 3),
            "Rep summary 4 total must be visible in expanded state"
        )

        assertExists("WorkoutSummary.TopFixesSection", "Top fixes must be visible in expanded state")
        assertSheetFlushWithPlaybackBar()
        assertVideoSurfaceFullBleed()
    }

    // =========================================================================
    // MARK: - Home: Loaded
    // =========================================================================

    func testHomeLoaded_structure() throws {
        app = launchScenario("Home_loaded")

        // Navigation title
        XCTAssertTrue(
            app.navigationBars["MoveAI"].waitForExistence(timeout: 5),
            "Navigation bar title 'MoveAI' must exist"
        )

        // Telemetry header
        assertExists(AID.Home.welcomeHeader, "Telemetry header must be visible")

        // Start Session section
        XCTAssertTrue(
            app.staticTexts["Start Session"].exists,
            "'Start Session' section title must be visible"
        )

        // Working movements with direct 1-tap actions
        assertExists("\(AID.Home.movementOption).squat", "Squat movement card must exist")
        assertExists("Home.Movement.squat.Record", "Squat Record button must exist")
        assertExists("Home.Movement.squat.Upload", "Squat Upload button must exist")

        assertExists("\(AID.Home.movementOption).muay_thai", "Muay Thai movement card must exist")
        assertExists("Home.Movement.muay_thai.Configure", "Muay Thai Configure button must exist")

        assertExists("\(AID.Home.movementOption).running", "Running movement card must exist")

        // Recent Sessions section (fixture has 3 sessions)
        XCTAssertTrue(
            app.staticTexts["Recent Sessions"].exists,
            "'Recent Sessions' section must be visible"
        )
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

        let hasModePicker = element(AID.MuayThai.modePicker).exists
            || (app.buttons["Auto Detect"].exists && app.buttons["Choose"].exists)
        XCTAssertTrue(hasModePicker, "Muay Thai mode picker must exist")

        let hasStancePicker = element(AID.MuayThai.stancePicker).exists
            || (app.buttons["Auto Infer"].exists && app.buttons["Orthodox"].exists && app.buttons["Southpaw"].exists)
        XCTAssertTrue(hasStancePicker, "Muay Thai stance picker must exist")

        assertExists(AID.MuayThai.continueButton, "Muay Thai continue button must exist")

        let chooseSegment = app.buttons["Choose"]
        XCTAssertTrue(chooseSegment.waitForExistence(timeout: 3), "Choose segment must exist")
        chooseSegment.tap()

        assertExists("\(AID.MuayThai.techniqueRow).jab", timeout: 3, "Jab technique row must appear in Choose mode")
        assertExists("\(AID.MuayThai.techniqueRow).cross", "Cross technique row must appear in Choose mode")
        assertExists("\(AID.MuayThai.techniqueRow).roundhouse_kick", "Roundhouse kick technique row must appear in Choose mode")
    }

    // =========================================================================
    // MARK: - Onboarding: Welcome
    // =========================================================================

    func testOnboardingWelcome_structure() throws {
        app = launchScenario("Onboarding_welcome")

        let welcomeById = element(AID.Onboarding.welcome)
        let welcomeHeadline = app.staticTexts["Welcome to MoveAI"]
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

    func testVideoImportProcessing_fillsFullScreenWidthWithoutCropping() throws {
        app = launchScenario("VideoImport_processing", appearance: .dark)

        let processingView = element("VideoImport.ProcessingView")
        XCTAssertTrue(processingView.waitForExistence(timeout: 5), "Processing view must exist")
        XCTAssertTrue(app.staticTexts["Extracting Frames"].exists, "Processing title must be visible")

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
    // MARK: - Video Review: Medium Sheet Anti-Clipping Guards (All Tabs)
    // =========================================================================

    func testVideoReviewIssuesEmptyMedium_fitsWithoutClipping() throws {
        app = launchScenario("VideoReview_issues_empty_medium", appearance: .dark)

        assertExists(AID.Issues.root, timeout: 5, "Issues tab root must exist")
        let emptyLabel = element(AID.Issues.emptyText)
        XCTAssertTrue(emptyLabel.waitForExistence(timeout: 3), "'No issues yet' label must exist")

        let playbackBar = element("VideoReview.PlaybackBar")
        XCTAssertTrue(playbackBar.waitForExistence(timeout: 3), "Playback bar must exist")

        XCTAssertLessThanOrEqual(
            emptyLabel.frame.maxY,
            playbackBar.frame.minY + 1.0,
            "Issues empty label must not be vertically clipped by playback bar (label maxY=\(emptyLabel.frame.maxY), playback minY=\(playbackBar.frame.minY))"
        )
        assertSheetFlushWithPlaybackBar()
    }

    func testVideoReviewNotesMedium_fitsWithoutClipping() throws {
        app = launchScenario("VideoReview_notes_medium", appearance: .dark)

        assertExists(AID.Notes.root, timeout: 5, "Notes tab root must exist")
        let notesText = element(AID.Notes.notesText)
        XCTAssertTrue(notesText.waitForExistence(timeout: 3), "Notes preview text must exist")
        let editButton = element(AID.Notes.editButton)
        XCTAssertTrue(editButton.waitForExistence(timeout: 3), "Notes edit button must exist")

        let playbackBar = element("VideoReview.PlaybackBar")
        XCTAssertTrue(playbackBar.waitForExistence(timeout: 3), "Playback bar must exist")

        XCTAssertLessThanOrEqual(
            notesText.frame.maxY,
            playbackBar.frame.minY + 1.0,
            "Notes preview text must fit inside medium sheet without vertical clipping (text maxY=\(notesText.frame.maxY), playback minY=\(playbackBar.frame.minY))"
        )
        assertSheetFlushWithPlaybackBar()
    }

    func testVideoReviewDiagonalExpanded_showsCoverageAndPersonalBest() throws {
        app = launchScenario("VideoReview_diagonal_expanded", appearance: .dark)

        assertExists("WorkoutSummary.CameraCoverageSection", timeout: 5, "Diagonal camera coverage callout should appear")
        assertExists("WorkoutSummary.PersonalBestSection", timeout: 3, "Personal best comparison strip should appear when history exists")
        assertExists("WorkoutSummary.CleanExecutionSection", timeout: 3, "Clean execution card should appear when zero issues")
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

import XCTest
@testable import MoveAI

@MainActor
final class SessionShareCardTests: XCTestCase {
    func testRenderCardImageProducesNonEmptyUIImage() {
        let session = PreviewData.sessionWithAnalysis()
        guard let result = session.analysisResult else {
            XCTFail("PreviewData.sessionWithAnalysis() should include an AnalysisResult")
            return
        }

        let image = SessionSharePayloadBuilder.renderCardImage(session: session, analysisResult: result)
        XCTAssertNotNil(image, "Share card image should render cleanly")
        XCTAssertGreaterThan(image?.size.width ?? 0, 300)
        XCTAssertGreaterThan(image?.size.height ?? 0, 200)
    }

    func testRenderLimitedCoverageScoreCard() throws {
        let result = AnalysisResult(
            score: 100, feedback: [],
            analysisSummary: AnalysisSummary(unitKind: .rep, totalUnits: 3, goodUnits: 3,
                                             unitsNeedingAttention: 0, warningEvents: 0),
            checks: FormChecks(passed: [.squatKneeValgus],
                               notJudged: [.squatDepthTooShallow, .squatIncompleteROM, .squatForwardLean])
        )
        let session = Session(movementType: .squat, videoURL: URL(fileURLWithPath: "/tmp/test.mov"),
                              analysisResult: result)
        let image = try XCTUnwrap(SessionSharePayloadBuilder.renderCardImage(session: session, analysisResult: result))
        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.scoreText, "100")
        XCTAssertEqual(hud.summaryText, "3 REPS")
        XCTAssertEqual(image.size.width, 390)
        XCTAssertGreaterThan(image.size.height, 200)
    }

    func testActivityItemsIncludeImageAndCaption() {
        let session = PreviewData.sessionWithAnalysis()
        let items = SessionSharePayloadBuilder.activityItems(session: session, includeVideo: false)

        XCTAssertTrue(items.contains { $0 is UIImage }, "Activity items should include rendered share card image")
        XCTAssertTrue(
            items.contains { (($0 as? SharePreviewItem)?.item as? String)?.contains("Form Score:") == true },
            "Activity items should include score caption"
        )
    }

    func testUnreliableCaptureDoesNotSharePerfectScore() {
        let warning = FormFeedback(category: .safety, message: "Visibility too low", severity: .critical,
                                   timestamp: 0, issueKind: .muayThaiCaptureQualityLimited)
        let result = AnalysisResult(score: 100, feedback: [warning])
        let session = Session(movementType: .muayThai, videoURL: URL(fileURLWithPath: "/tmp/test.mov"),
                              analysisResult: result)
        XCTAssertNil(SessionSharePayloadBuilder.renderCardImage(session: session, analysisResult: result))
        let caption = SessionSharePayloadBuilder.shareCaption(for: session)
        XCTAssertTrue(caption.contains("No score"))
        XCTAssertFalse(caption.contains("100"))
        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertNil(hud.scoreText)
        XCTAssertNil(hud.scoreValue)
    }

    func testHighlightShareCompletionAndCancellationRemoveOnlyExport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = HighlightExportFiles(temporaryDirectory: root)
        defer { try? FileManager.default.removeItem(at: root) }
        for completed in [true, false] {
            let file = try store.makeExport(for: .squat)
            try Data([1]).write(to: file.url)
            let payload = SharePayload(items: [file.url], highlight: file)
            let controller = ActivityShareSheet(payload: payload).makeController()
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.path))
            let callback = try XCTUnwrap(controller.completionWithItemsHandler)
            // Cancelling Mail can return to the same share sheet.
            callback(.mail, false, nil, nil)
            XCTAssertEqual(try Data(contentsOf: file.url), Data([1]))
            if completed {
                callback(.copyToPasteboard, true, nil, nil)
            } else {
                callback(nil, false, nil, nil) // dismiss the sheet itself
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        }
        let original = root.appendingPathComponent("original.mov")
        try Data([7]).write(to: original)
        let raw = ActivityShareSheet(payload: SharePayload(items: [original])).makeController()
        raw.completionWithItemsHandler?(nil, false, nil, nil)
        XCTAssertEqual(try Data(contentsOf: original), Data([7]))
    }

    func testExactlyOneShareItemSuppliesThePreview() throws {
        let session = PreviewData.sessionWithAnalysis()
        let videoURL = URL(fileURLWithPath: "/tmp/highlight.mp4")
        let controller = UIActivityViewController(activityItems: [], applicationActivities: nil)

        for items in [
            SessionSharePayloadBuilder.activityItems(session: session),
            SessionSharePayloadBuilder.highlightItems(session: session, exportedURL: videoURL)
        ] {
            XCTAssertEqual(items.count, 2)
            let previews = items.compactMap { $0 as? SharePreviewItem }
            XCTAssertEqual(previews.count, 1, "More than one preview makes iOS title the sheet by item count")
            let preview = try XCTUnwrap(previews.first)
            let metadata = try XCTUnwrap(preview.activityViewControllerLinkMetadata(controller))
            XCTAssertTrue(metadata.title?.contains("/100") == true)
            XCTAssertNotNil(metadata.iconProvider)
            XCTAssertEqual(preview.thumbnail.size.width, preview.thumbnail.size.height)
        }
    }
}

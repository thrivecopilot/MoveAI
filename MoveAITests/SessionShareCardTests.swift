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

    func testActivityItemsIncludeImageAndCaption() {
        let session = PreviewData.sessionWithAnalysis()
        let items = SessionSharePayloadBuilder.activityItems(session: session, includeVideo: false)

        XCTAssertTrue(items.contains { $0 is UIImage }, "Activity items should include rendered share card image")
        XCTAssertTrue(
            items.contains { ($0 as? String)?.contains("Form Score:") == true },
            "Activity items should include score caption"
        )
    }
}

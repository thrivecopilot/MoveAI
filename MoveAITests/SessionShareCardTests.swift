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
        let previews = SessionSharePayloadBuilder.activityItems(session: session, includeVideo: false)
            .compactMap { $0 as? SharePreviewItem }
        let items = previews.map(\.item)

        XCTAssertTrue(items.contains { $0 is UIImage }, "Activity items should include rendered share card image")
        XCTAssertTrue(
            items.contains { ($0 as? String)?.contains("Form Score:") == true },
            "Activity items should include score caption"
        )
    }

    func testEveryShareItemSuppliesTitleAndThumbnail() throws {
        let session = PreviewData.sessionWithAnalysis()
        let videoURL = URL(fileURLWithPath: "/tmp/highlight.mp4")
        let items = SessionSharePayloadBuilder.activityItems(session: session)
            + SessionSharePayloadBuilder.highlightItems(session: session, exportedURL: videoURL)
        let controller = UIActivityViewController(activityItems: [], applicationActivities: nil)

        XCTAssertEqual(items.count, 4)
        for item in items {
            let preview = try XCTUnwrap(item as? SharePreviewItem)
            let metadata = try XCTUnwrap(preview.activityViewControllerLinkMetadata(controller))
            XCTAssertTrue(metadata.title?.contains("/100") == true)
            XCTAssertNotNil(metadata.iconProvider)
            XCTAssertEqual(preview.thumbnail.size.width, preview.thumbnail.size.height)
        }
    }
}

import AVFoundation
import SwiftUI
import XCTest
@testable import MoveAI

@MainActor
final class CameraPreviewTests: XCTestCase {
    func testPictureAddedBeforeLayoutFillsTheViewAfterwards() {
        let view = CameraPreviewContainer()
        let layer = AVCaptureVideoPreviewLayer()
        view.previewLayer = layer
        XCTAssertTrue(layer.superlayer === view.layer)
        view.frame = CGRect(x: 0, y: 0, width: 393, height: 783)
        view.layoutIfNeeded()
        XCTAssertEqual(layer.frame, view.bounds)
        view.frame = CGRect(x: 0, y: 0, width: 783, height: 393)
        view.layoutIfNeeded()
        XCTAssertEqual(layer.frame, view.bounds)
    }

    func testReplacingThePictureRemovesTheOldOne() {
        let view = CameraPreviewContainer(frame: CGRect(x: 0, y: 0, width: 393, height: 783))
        let old = AVCaptureVideoPreviewLayer(), new = AVCaptureVideoPreviewLayer()
        view.previewLayer = old
        view.previewLayer = new
        view.layoutIfNeeded()
        XCTAssertNil(old.superlayer)
        XCTAssertEqual(new.frame, view.bounds)
        view.previewLayer = nil
        XCTAssertNil(new.superlayer)
    }

    /// The camera screen makes the picture while SwiftUI is still opening the screen.
    func testPictureMadeWhileTheScreenOpensFillsIt() throws {
        let layer = AVCaptureVideoPreviewLayer()
        // Without a scene, the window never gives its views a size.
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        window.rootViewController = UIHostingController(rootView: OpeningScreen(layer: layer))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let deadline = Date().addingTimeInterval(5)
        while layer.frame.isEmpty, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let container = try XCTUnwrap(layer.superlayer)
        XCTAssertGreaterThan(layer.frame.width, 300)
        XCTAssertGreaterThan(layer.frame.height, 700)
        XCTAssertEqual(layer.frame, container.bounds)
    }

    private struct OpeningScreen: View {
        let layer: AVCaptureVideoPreviewLayer
        @State private var shown: AVCaptureVideoPreviewLayer?
        var body: some View {
            CameraPreviewView(previewLayer: shown)
                .ignoresSafeArea()
                .onChange(of: true, initial: true) { _, _ in shown = layer }
        }
    }
}

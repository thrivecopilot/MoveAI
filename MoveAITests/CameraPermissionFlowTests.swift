import XCTest
@testable import MoveAI

final class CameraPermissionFlowTests: XCTestCase {
    func testDeniedReturnFromSettingsStartsWithoutAnotherTap() {
        var flow = CameraPermissionFlow(access: .denied)
        XCTAssertNil(flow.open(current: .denied))
        XCTAssertEqual(flow.access.prompt, .settings)
        XCTAssertEqual(flow.foreground(current: .authorized), .setup)
        XCTAssertNil(flow.access.prompt)
        XCTAssertNil(flow.foreground(current: .authorized))
        // A real disconnect still allows an explicit Retry camera action.
        XCTAssertEqual(flow.open(current: .authorized), .setup)
    }

    func testRestrictedAccessDoesNotOfferPermissionRequest() {
        var flow = CameraPermissionFlow(access: .notDetermined)
        XCTAssertNil(flow.open(current: .restricted))
        XCTAssertEqual(flow.access.prompt, .unavailable)
        XCTAssertNil(flow.foreground(current: .restricted))
    }

    func testFirstPermissionRequestIsNotDuplicatedByForegroundOrButton() {
        var flow = CameraPermissionFlow(access: .notDetermined)
        XCTAssertEqual(flow.access.prompt, .allow)
        XCTAssertEqual(flow.open(current: .notDetermined), .request)
        XCTAssertTrue(flow.isRequesting)
        XCTAssertNil(flow.open(current: .notDetermined))
        XCTAssertNil(flow.foreground(current: .notDetermined))
        XCTAssertEqual(flow.authorizationCompleted(current: .authorized), .setup)
        XCTAssertFalse(flow.isRequesting)
        XCTAssertNil(flow.foreground(current: .authorized))
    }

    func testForegroundMaySeeGrantBeforeCallbackButStartsOnlyOnce() {
        var flow = CameraPermissionFlow(access: .notDetermined)
        XCTAssertEqual(flow.open(current: .notDetermined), .request)
        XCTAssertEqual(flow.foreground(current: .authorized), .setup)
        XCTAssertNil(flow.authorizationCompleted(current: .authorized))
        XCTAssertNil(flow.foreground(current: .authorized))
    }

    func testRevocationStopsCaptureAndRegainingAccessRestarts() {
        var flow = CameraPermissionFlow(access: .authorized)
        XCTAssertEqual(flow.open(current: .authorized), .setup)
        XCTAssertEqual(flow.foreground(current: .denied), .stop)
        XCTAssertEqual(flow.access.prompt, .settings)
        XCTAssertNil(flow.foreground(current: .denied))
        XCTAssertEqual(flow.foreground(current: .authorized), .setup)
    }

    func testCloseBeforeSystemPromptReturnsCannotResurrectCamera() {
        var flow = CameraPermissionFlow(access: .notDetermined)
        XCTAssertEqual(flow.open(current: .notDetermined), .request)
        flow.close()
        XCTAssertNil(flow.foreground(current: .authorized))
        XCTAssertNil(flow.authorizationCompleted(current: .authorized))
        XCTAssertEqual(flow.open(current: .authorized), .setup)
    }

    func testForegroundByItselfDoesNotAskForPermission() {
        var flow = CameraPermissionFlow(access: .authorized)
        XCTAssertEqual(flow.open(current: .authorized), .setup)
        XCTAssertEqual(flow.foreground(current: .notDetermined), .stop)
        XCTAssertNil(flow.foreground(current: .notDetermined))
        XCTAssertEqual(flow.open(current: .notDetermined), .request)
    }
}

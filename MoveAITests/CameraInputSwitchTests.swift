import XCTest
@testable import MoveAI

final class CameraInputSwitchTests: XCTestCase {
    private final class Session {
        var active: String?
        var calls: [String] = []
        var allowed: Set<String> = ["front", "back"]
        init(_ active: String? = "back") { self.active = active }

        func replace(with candidate: String?) -> CameraInputSwitch.Outcome {
            CameraInputSwitch.replace(previous: active, candidate: candidate, begin: { self.calls.append("begin") },
                commit: { self.calls.append("commit") },
                remove: { XCTAssertEqual(self.active, $0); self.active = nil; self.calls.append("remove " + $0) },
                canAdd: { self.active == nil && self.allowed.contains($0) },
                add: { XCTAssertNil(self.active); self.active = $0; self.calls.append("add " + $0) })
        }
    }

    func testMissingCandidateDoesNotDisconnectCurrentInputOrReconfigure() {
        let session = Session()
        XCTAssertEqual(session.replace(with: nil), .keptPrevious)
        XCTAssertEqual(session.active, "back")
        XCTAssertTrue(session.calls.isEmpty)
    }

    func testRejectedCandidateRestoresOriginalWithinSameConfiguration() {
        let session = Session()
        session.allowed = ["back"]
        XCTAssertEqual(session.replace(with: "front"), .keptPrevious)
        XCTAssertEqual(session.active, "back")
        XCTAssertEqual(session.calls, ["begin", "remove back", "add back", "commit"])
    }

    func testSuccessfulSwitchAndReturn() {
        let session = Session()
        XCTAssertEqual(session.replace(with: "front"), .switched)
        XCTAssertEqual(session.active, "front")
        XCTAssertEqual(session.replace(with: "back"), .switched)
        XCTAssertEqual(session.active, "back")
        XCTAssertEqual(session.calls, ["begin", "remove back", "add front", "commit",
                                       "begin", "remove front", "add back", "commit"])
    }

    func testRollbackFailureReportsNoInputAndRetryCanReconnect() {
        let session = Session()
        session.allowed = []
        XCTAssertEqual(session.replace(with: "front"), .noInput)
        XCTAssertNil(session.active)
        XCTAssertEqual(session.calls, ["begin", "remove back", "commit"])
        XCTAssertEqual(session.replace(with: nil), .noInput)
        session.allowed = ["front"]
        XCTAssertEqual(session.replace(with: "front"), .switched)
        XCTAssertEqual(session.active, "front")
    }
}

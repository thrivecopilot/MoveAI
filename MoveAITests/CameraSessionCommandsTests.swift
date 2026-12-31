import Foundation
import XCTest
@testable import MoveAI

/// A blocking driver like AVCaptureSession, with explicit latches rather than wall-clock sleeps.
private final class SessionProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var running: Bool
    private var events: [String] = []
    let entered = XCTestExpectation(description: "driver entered")
    let release = DispatchSemaphore(value: 0)
    var log: [String] { lock.withLock { events } }
    var isRunning: Bool { lock.withLock { running } }
    init(running: Bool) { self.running = running }
    func note(_ value: String) { lock.withLock { events.append(value) } }
    func change(_ value: Bool, hold: Bool) {
        XCTAssertFalse(Thread.isMainThread)
        let name = value ? "start" : "stop"
        note(name + " entered")
        if hold {
            entered.fulfill()
            XCTAssertEqual(release.wait(timeout: .now() + 5), .success)
        }
        lock.withLock { running = value; events.append(name + " returned") }
    }
}

@MainActor
final class CameraSessionCommandsTests: XCTestCase {
    func testCloseWhileStartIsBlockedThenReopenWithSwitch() async {
        let commands = CameraSessionCommands(), probe = SessionProbe(running: false)
        func request(_ wanted: Bool, hold: Bool = false) -> Task<Void, Never> {
            commands.enqueue {
                _ = await commands.setRunning(wanted, isRunning: { probe.isRunning },
                    start: { probe.change(true, hold: hold) }, stop: { probe.change(false, hold: hold) })
            }
        }
        _ = request(true, hold: true)
        await fulfillment(of: [probe.entered], timeout: 5)
        // The UI remains responsive even while the driver hasn't updated its running flag.
        let change = commands.enqueue { probe.note("configure"); probe.note("commit") }
        _ = request(false)
        let reopen = request(true)
        XCTAssertEqual(probe.log, ["start entered"])
        probe.release.signal()
        await change.value
        await reopen.value
        XCTAssertTrue(probe.isRunning)
        XCTAssertEqual(probe.log, ["start entered", "start returned", "configure", "commit",
                                   "stop entered", "stop returned", "start entered", "start returned"])
    }

    func testReopenWhileStopIsBlockedAndDuplicateOpenDoesNotStartTwice() async {
        let commands = CameraSessionCommands(), probe = SessionProbe(running: true)
        func request(_ wanted: Bool) -> Task<Void, Never> {
            commands.enqueue {
                _ = await commands.setRunning(wanted, isRunning: { probe.isRunning },
                    start: { probe.change(true, hold: false) }, stop: { probe.change(false, hold: true) })
            }
        }
        _ = request(false)
        await fulfillment(of: [probe.entered], timeout: 5)
        _ = request(true)
        let duplicate = request(true)
        probe.release.signal()
        await duplicate.value
        XCTAssertTrue(probe.isRunning)
        XCTAssertEqual(probe.log, ["stop entered", "stop returned", "start entered", "start returned"])
    }

    func testCloseBeforeStartReturnsLeavesCameraOff() async {
        let commands = CameraSessionCommands(), probe = SessionProbe(running: false)
        func request(_ wanted: Bool) -> Task<Void, Never> {
            commands.enqueue {
                _ = await commands.setRunning(wanted, isRunning: { probe.isRunning },
                    start: { probe.change(true, hold: true) }, stop: { probe.change(false, hold: false) })
            }
        }
        _ = request(true)
        await fulfillment(of: [probe.entered], timeout: 5)
        let close = request(false)
        probe.release.signal()
        await close.value
        XCTAssertFalse(probe.isRunning)
        XCTAssertEqual(probe.log, ["start entered", "start returned", "stop entered", "stop returned"])
    }
}

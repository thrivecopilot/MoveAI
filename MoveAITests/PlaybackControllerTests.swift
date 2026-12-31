import AVFoundation
import XCTest
@testable import MoveAI

/// Runs a real player on a repo clip, so it needs a simulator, device or Mac.
@MainActor
final class PlaybackControllerTests: XCTestCase {
    private func makeReadyController() async throws -> PlaybackController {
        let url = MuayThaiLabeledFixtureRunner.testVideosDirectory().appendingPathComponent("jab_only.mov")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "jab_only.mov is not available here")
        let playback = PlaybackController(videoURL: try await Self.silentCopy(of: url))
        playback.setup()
        try await waitUntil("player is ready") { playback.playerStatus == .readyToPlay && playback.duration > 0 }
        return playback
    }

    private static var silentClip: URL?

    override class func tearDown() {
        MainActor.assumeIsolated {
            if let silentClip { try? FileManager.default.removeItem(at: silentClip) }
            silentClip = nil
        }
        super.tearDown()
    }

    /// The same frames without the sound track. When a Mac's sound output is stuck, for example
    /// with the lid closed, a clip with sound stays at 0 and every playback test times out.
    private static func silentCopy(of url: URL) async throws -> URL {
        if let silentClip { return silentClip }
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let source = try XCTUnwrap(tracks.first)
        let (range, transform) = try await source.load(.timeRange, .preferredTransform)
        let composition = AVMutableComposition()
        let track = try XCTUnwrap(composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        try track.insertTimeRange(range, of: source, at: .zero)
        track.preferredTransform = transform

        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("silent-\(UUID().uuidString).mov")
        let export = try XCTUnwrap(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        export.outputURL = copy
        export.outputFileType = .mov
        await export.export()
        if let error = export.error { throw error }
        XCTAssertEqual(export.status, .completed)
        silentClip = copy
        return copy
    }

    private func waitUntil(_ what: String, _ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Timed out waiting until \(what)")
    }

    func testLoadsRealFrameTimes() async throws {
        let playback = try await makeReadyController()
        try await waitUntil("frame times are loaded") { !playback.frameTimes.starts.isEmpty }
        let starts = playback.frameTimes.starts
        XCTAssertEqual(starts.count, 190)
        XCTAssertEqual(try XCTUnwrap(starts.first), 0, accuracy: 0.001)
        XCTAssertLessThan(try XCTUnwrap(starts.last), playback.duration)
    }

    func testFastDragShowsNewFramesAndEndsExactly() async throws {
        let playback = try await makeReadyController()
        var shown: Set<Double> = []
        for step in 1...60 {
            playback.performSeek(to: Double(step) * 0.05, precision: .interactive)
            try await Task.sleep(nanoseconds: 16_000_000)
            shown.insert(playback.overlayClock.time)
        }
        playback.performSeek(to: 3.0, precision: .exact)

        XCTAssertGreaterThan(shown.count, 5, "The picture must keep changing during the drag")
        try await waitUntil("the last seek ends") { abs(playback.overlayClock.time - 3.0) < 0.04 }
        XCTAssertEqual(playback.currentTime, 3.0, accuracy: 0.01)
    }

    func testSkeletonClockFollowsQuarterSpeed() async throws {
        let playback = try await makeReadyController()
        playback.setPlaybackRate(0.25)
        playback.togglePlayPause()
        try await waitUntil("playback starts") { playback.overlayClock.time > 0 }

        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 50_000_000)
            let playerTime = CMTimeGetSeconds(try XCTUnwrap(playback.player).currentTime())
            // One frame of the video, plus one missed display refresh.
            XCTAssertEqual(playback.overlayClock.time, playerTime, accuracy: 1.0 / 30 + 0.02)
        }
        XCTAssertEqual(try XCTUnwrap(playback.player).rate, 0.25)
        playback.togglePlayPause()
        XCTAssertFalse(playback.overlayClock.isRunning)
    }

    func testReplayStopsAtTheFaultAndRestoresSpeed() async throws {
        let playback = try await makeReadyController()
        playback.playReplay(from: 1.0, to: 1.3, rate: 0.5)
        XCTAssertEqual(playback.playbackRate, 0.5)
        try await waitUntil("the replay stops") { !playback.isPlaying }
        try await waitUntil("it holds on the fault") { abs(playback.currentTime - 1.3) < 0.05 }
        XCTAssertEqual(playback.playbackRate, 1)
    }

    /// A fault near the end asks for a second after it, which can be more than the clip has.
    func testReplayPastTheEndHoldsOnTheLastFrame() async throws {
        let playback = try await makeReadyController()
        try await waitUntil("frame times are loaded") { !playback.frameTimes.starts.isEmpty }
        let lastFrame = try XCTUnwrap(playback.frameTimes.starts.last)
        playback.loops = true

        for end in [playback.duration - 0.01, playback.duration, playback.duration + 0.8] {
            playback.playReplay(from: playback.duration - 0.5, to: end, rate: 0.5)
            XCTAssertEqual(playback.playbackRate, 0.5)
            try await waitUntil("the replay to \(end) stops") { !playback.isPlaying }
            // Time for a late end-of-video notification to arrive.
            try await Task.sleep(nanoseconds: 500_000_000)
            XCTAssertFalse(playback.isPlaying)
            XCTAssertEqual(playback.currentTime, lastFrame, accuracy: 0.05)
            XCTAssertEqual(playback.playbackRate, 1)
        }

        playback.play()
        try await waitUntil("normal playback loops again") { playback.currentTime < 1 }
        XCTAssertTrue(playback.isPlaying)
        playback.pause()
    }

    func testPlayFromTheVeryEndStartsOver() async throws {
        let playback = try await makeReadyController()
        playback.performSeek(to: playback.duration)
        try await Task.sleep(nanoseconds: 500_000_000)
        playback.play()
        try await waitUntil("it plays from the start") { playback.currentTime > 0 && playback.currentTime < 1 }
        XCTAssertTrue(playback.isPlaying)
        playback.pause()
    }

    func testLoopStartsAgainAtTheEnd() async throws {
        let playback = try await makeReadyController()
        playback.loops = true
        playback.performSeek(to: playback.duration - 0.4)
        playback.play()
        try await waitUntil("it starts again") { playback.currentTime < 1 }
        XCTAssertTrue(playback.isPlaying)
        playback.pause()
    }
}

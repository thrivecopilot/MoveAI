//
//  ShareVideoExporterTests.swift
//  MoveAITests
//
//  Deterministic unit tests for ShareVideoExporter orientation math,
//  the body drawn on the clip, HUD badge metadata, key times,
//  and missing-file error handling.
//

import AVFoundation
import CoreGraphics
import XCTest
@testable import MoveAI

final class ShareVideoExporterTests: XCTestCase {

    // MARK: - Orientation & Render Size

    func testOrientedRenderSizeIdentityLandscape() {
        let size = ShareVideoExporter.orientedRenderSize(
            naturalSize: CGSize(width: 1920, height: 1080),
            preferredTransform: .identity
        )
        XCTAssertEqual(size.width, 1920, accuracy: 0.5)
        XCTAssertEqual(size.height, 1080, accuracy: 0.5)
    }

    func testOrientedRenderSizePortrait90DegreesClockwise() {
        // Standard iPhone portrait preferredTransform: 90° CW with tx = 1080.
        let portraitTransform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        let size = ShareVideoExporter.orientedRenderSize(
            naturalSize: CGSize(width: 1920, height: 1080),
            preferredTransform: portraitTransform
        )
        XCTAssertEqual(size.width, 1080, accuracy: 0.5)
        XCTAssertEqual(size.height, 1920, accuracy: 0.5)
    }

    func testOrientedRenderSizePortrait270Degrees() {
        let transform = CGAffineTransform(rotationAngle: -.pi / 2)
        let size = ShareVideoExporter.orientedRenderSize(
            naturalSize: CGSize(width: 1280, height: 720),
            preferredTransform: transform
        )
        XCTAssertEqual(size.width, 720, accuracy: 0.5)
        XCTAssertEqual(size.height, 1280, accuracy: 0.5)
    }

    func testOrientedRenderSizeInvalidNaturalSizeReturnsZero() {
        XCTAssertEqual(
            ShareVideoExporter.orientedRenderSize(
                naturalSize: CGSize(width: 0, height: 1080),
                preferredTransform: .identity
            ),
            .zero
        )
    }

    func testNormalizedVideoTransformShiftsRotatedRectToOrigin() {
        let naturalSize = CGSize(width: 1920, height: 1080)
        let pureRotation = CGAffineTransform(rotationAngle: .pi / 2)
        let normalized = ShareVideoExporter.normalizedVideoTransform(
            naturalSize: naturalSize,
            preferredTransform: pureRotation
        )
        let mappedRect = CGRect(origin: .zero, size: naturalSize).applying(normalized)
        XCTAssertEqual(mappedRect.minX, 0, accuracy: 0.5)
        XCTAssertEqual(mappedRect.minY, 0, accuracy: 0.5)
        XCTAssertEqual(mappedRect.width, 1080, accuracy: 0.5)
        XCTAssertEqual(mappedRect.height, 1920, accuracy: 0.5)
    }

    // MARK: - The Body

    private let renderSize = CGSize(width: 1080, height: 1920)
    private let sideJoints: [(String, CGPoint)] = [
        ("leftShoulder", CGPoint(x: 0.4, y: 0.7)), ("leftHip", CGPoint(x: 0.45, y: 0.5)), ("leftKnee", CGPoint(x: 0.45, y: 0.3))
    ]

    /// A pose moved right by `x`, stored at `clock`.
    private func pose(_ index: Int, clock: TimeInterval, x: Double = 0, sideways: Bool = false) -> PoseDetectionResult {
        let keypoints = sideJoints.map { name, point -> PoseKeypoint in
            let upright = CGPoint(x: point.x + x, y: point.y)
            let position = sideways ? CGPoint(x: 1 - upright.y, y: upright.x) : upright
            return PoseKeypoint(name: name, position: position, confidence: 0.9)
        }
        // Below the confidence that is drawn.
        let ankle = PoseKeypoint(name: "leftAnkle", position: CGPoint(x: 0.45, y: 0.1), confidence: 0.2)
        return PoseDetectionResult(keypoints: keypoints + [ankle], frameIndex: index, timestamp: Date(timeIntervalSince1970: clock))
    }

    private func frames(
        _ poses: [PoseDetectionResult], isRecordedLive: Bool = false, duration: TimeInterval, frameTimes: VideoFrameTimes = VideoFrameTimes()
    ) -> [ShareVideoPoseFrame] {
        ShareVideoExporter.poseFrames(
            for: poses, isRecordedLive: isRecordedLive, renderSize: renderSize, duration: duration, frameRate: 30, frameTimes: frameTimes
        )
    }

    func testBodyIsDrawnWhereItIsInTheVideo() throws {
        let imported = try XCTUnwrap(frames((0..<30).map { pose($0, clock: Double($0) / 30) }, duration: 1).first)
        let older = try XCTUnwrap(frames(
            (0..<30).map { pose($0, clock: 1_735_689_600 + Double($0) / 30, sideways: true) }, isRecordedLive: true, duration: 1
        ).first)
        for frame in [imported, older] {
            let dots = frame.limbs.flatMap(\.dots)
            for (_, point) in sideJoints {
                let x = point.x * 1080, y = (1 - point.y) * 1920
                XCTAssertTrue(dots.contains { abs($0.x - x) < 0.5 && abs($0.y - y) < 0.5 }, "missing \(x), \(y) in \(dots)")
            }
            XCTAssertFalse(dots.contains { abs($0.y - 0.9 * 1920) < 1 }, "The ankle was not seen clearly")
        }
    }

    func testClipShowsTheSamePosesAsReviewAtEveryMoment() {
        // Phone videos have uneven frames, and an older recording's poses are timed from the video's end.
        let starts = (0..<60).map { Double($0) / 30 + ($0 % 2 == 0 ? 0 : 0.006) }
        let frameTimes = VideoFrameTimes(starts: starts, averageFrameRate: 30)
        let imported = (0..<60).map { pose($0, clock: Double($0) / 30, x: Double($0) / 200) }
        let older = (0..<45).map { pose($0, clock: 1_735_689_600 + Double($0) / 30, x: Double($0) / 200, sideways: true) }

        // Not a whole number of frames, as in most videos.
        for (poses, isRecordedLive) in [(imported, false), (older, true)] {
            let track = PoseTrack(poses: poses, isRecordedLive: isRecordedLive, duration: 1.985, frameTimes: frameTimes)
            let projection = PoseProjection(size: renderSize, isRecordedLive: isRecordedLive)
            let result = frames(poses, isRecordedLive: isRecordedLive, duration: 1.985, frameTimes: frameTimes)
            XCTAssertEqual(result.count, 60)
            for (index, frame) in result.enumerated() {
                let inReview = track.pose(at: frameTimes.frameStart(at: Double(index) / 30))?.point(.leftHip, in: projection)
                let drawn = frame.limbs.flatMap(\.dots)
                if let inReview {
                    XCTAssertTrue(drawn.contains { hypot($0.x - inReview.x, $0.y - inReview.y) < 0.01 }, "frame \(index)")
                } else {
                    XCTAssertTrue(drawn.isEmpty, "frame \(index)")
                }
            }
        }
        // Poses cover the last 1.5 of 2 seconds, so nothing is drawn at the start.
        XCTAssertTrue(frames(older, isRecordedLive: true, duration: 1.985).first?.limbs.isEmpty ?? false)
    }

    // MARK: - HUD Badge Metadata

    func testHUDBadgeMetadataForSquatWithRepSummary() {
        let summary = AnalysisSummary(
            unitKind: .rep,
            totalUnits: 3,
            goodUnits: 3,
            unitsNeedingAttention: 0,
            warningEvents: 0
        )
        let session = Session(
            movementType: .squat,
            videoURL: URL(fileURLWithPath: "/tmp/nonexistent.mp4"),
            analysisResult: AnalysisResult(score: 88.2, feedback: [], analysisSummary: summary,
                                           checks: FormChecks(passed: [.squatDepthTooShallow]))
        )

        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.eyebrow, "MOVEAI")
        XCTAssertEqual(hud.movementTitle, "SQUAT")
        XCTAssertEqual(hud.scoreText, "88")
        XCTAssertEqual(hud.summaryText, "3/3 GOOD")
    }

    func testHUDBadgeMetadataForMuayThaiWithStrikeSummary() {
        let summary = AnalysisSummary(
            unitKind: .strike,
            totalUnits: 8,
            goodUnits: 7,
            unitsNeedingAttention: 1,
            warningEvents: 1
        )
        let session = Session(
            movementType: .muayThai,
            technique: .roundhouseKick,
            videoURL: URL(fileURLWithPath: "/tmp/nonexistent.mp4"),
            analysisResult: AnalysisResult(score: 91, feedback: [], analysisSummary: summary)
        )

        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.movementTitle, "MUAY THAI · ROUNDHOUSE KICK")
        XCTAssertEqual(hud.scoreText, "91")
        XCTAssertEqual(hud.summaryText, "8 STRIKES")
    }

    func testHUDBadgeMetadataForRunningFallsBackToScoreTier() {
        let session = Session(
            movementType: .running,
            videoURL: URL(fileURLWithPath: "/tmp/nonexistent.mp4"),
            analysisResult: AnalysisResult(score: 86, feedback: [], checks: FormChecks(passed: [.runningLowCadence]))
        )

        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.movementTitle, "RUNNING")
        XCTAssertEqual(hud.scoreText, "86")
        XCTAssertEqual(hud.summaryText, "ELITE FORM")
    }

    func testHUDWithScoreButNoCountOrCheckListUsesNeutralFallback() {
        let session = Session(movementType: .running, videoURL: URL(fileURLWithPath: "/tmp/test.mov"),
                              analysisResult: AnalysisResult(score: 86, feedback: []))
        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.scoreText, "86")
        XCTAssertEqual(hud.summaryText, "FORM CLIP")
    }

    func testHUDBadgeMetadataWithoutAnalysisResult() {
        let session = Session(
            movementType: .deadlift,
            videoURL: URL(fileURLWithPath: "/tmp/nonexistent.mp4"),
            analysisResult: nil
        )

        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.movementTitle, "DEADLIFT")
        XCTAssertNil(hud.scoreText)
        XCTAssertEqual(hud.summaryText, "FORM CLIP")
    }

    // MARK: - Key Times

    func testWholeSecondTimestampsStillMoveOnEveryFrame() {
        // Pose files from older builds: 30 fps poses with fractional seconds dropped.
        let poses = (0..<60).map { pose($0, clock: Double($0 / 30), x: Double($0) / 200) }
        let hips = frames(poses, duration: 2).compactMap { $0.limbs.flatMap(\.dots).map(\.x).max() }
        XCTAssertEqual(hips.count, 60)
        XCTAssertGreaterThan(Set(hips).count, 55)
    }

    func testDiscreteKeyTimesHaveOneMoreEntryThanFramesAndEndAtOne() {
        let result = frames((0..<60).map { pose($0, clock: Double($0) / 30) }, duration: 2)
        let keyTimes = ShareVideoExporter.discreteKeyTimes(for: result)
        XCTAssertEqual(keyTimes.count, result.count + 1)
        XCTAssertEqual(keyTimes.first, 0)
        XCTAssertEqual(keyTimes.last, 1)
        XCTAssertEqual(keyTimes, keyTimes.sorted())
        // A frame's pose is in place when that frame is shown, never one frame late.
        for (index, keyTime) in keyTimes.dropLast().enumerated() {
            XCTAssertLessThanOrEqual(keyTime * 2, Double(index) / 30)
        }
        XCTAssertTrue(ShareVideoExporter.discreteKeyTimes(for: []).isEmpty)
        XCTAssertTrue(frames([], duration: 2).isEmpty)
    }

    /// The simulator cannot run a whole export: it crashes when Core Animation draws the badges.
    func testBodyIsTheRightWayUpInTheExportedLayers() throws {
        let size = CGSize(width: 180, height: 320)
        let result = ShareVideoExporter.poseFrames(
            for: (0..<30).map { pose($0, clock: Double($0) / 30) },
            isRecordedLive: false, renderSize: size, duration: 1, frameRate: 30, frameTimes: VideoFrameTimes()
        )
        let layer = ShareVideoExporter.buildPoseLayer(result, renderSize: size, duration: 1)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 180, height: 320, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        layer.render(in: context)
        let picture = try XCTUnwrap(context.makeImage())
        // White at the hip, the knee and on the line between them, black where they would be upside down.
        for y in [0.5, 0.6, 0.7] {
            XCTAssertGreaterThan(try TestVideo.brightness(of: picture, x: 0.45, y: y), 0.7, "y \(y)")
        }
        XCTAssertLessThan(try TestVideo.brightness(of: picture, x: 0.45, y: 0.35), 0.2)
    }

    func testNoFrameHasAnEmptyPart() throws {
        // Core Animation draws no lines at all when one frame's path contains an empty one.
        let nobody = PoseDetectionResult(keypoints: [], frameIndex: 0, timestamp: Date(timeIntervalSince1970: 0))
        let result = frames([nobody] + (1..<30).map { pose($0, clock: Double($0) / 30) }, duration: 1)
        let layer = ShareVideoExporter.buildPoseLayer(result, renderSize: renderSize, duration: 1)
        for sublayer in try XCTUnwrap(layer.sublayers) {
            let animation = try XCTUnwrap(sublayer.animation(forKey: "moveai.pose") as? CAKeyframeAnimation)
            for path in try XCTUnwrap(animation.values as? [CGPath]) where path.boundingBox.isNull {
                XCTAssertTrue(path.isEmpty)
            }
        }
    }

    // MARK: - Error Handling

    func testExportHighlightVideoThrowsMissingVideoFileForNonExistentURL() async {
        let missingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("moveai-missing-\(UUID().uuidString).mp4")
        let session = Session(
            movementType: .squat,
            videoURL: missingURL,
            analysisResult: AnalysisResult(score: 84, feedback: [])
        )

        do {
            _ = try await ShareVideoExporter.exportHighlightVideo(for: session)
            XCTFail("Expected missingVideoFile error for nonexistent video URL")
        } catch let error as ShareVideoExportError {
            XCTAssertEqual(error, .missingVideoFile(missingURL))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }
}

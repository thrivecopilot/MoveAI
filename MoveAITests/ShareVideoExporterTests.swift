//
//  ShareVideoExporterTests.swift
//  MoveAITests
//
//  Deterministic unit tests for ShareVideoExporter orientation math,
//  pose skeleton coordinate mapping, HUD badge metadata, keyTime
//  normalization, and missing-file error handling.
//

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

    // MARK: - Pose Coordinate Mapping & Skeleton Segments

    func testMappedPosePointUploadedVideoUsesBottomLeftOrigin() {
        let renderSize = CGSize(width: 1080, height: 1920)
        let point = ShareVideoExporter.mappedPosePoint(
            for: CGPoint(x: 0.25, y: 0.75),
            renderSize: renderSize,
            isRecordedLive: false
        )
        XCTAssertEqual(point.x, 270, accuracy: 0.01)
        XCTAssertEqual(point.y, 1440, accuracy: 0.01)
    }

    func testMappedPosePointLiveRecordingRotatesAndFlips() {
        let renderSize = CGSize(width: 1080, height: 1920)
        let point = ShareVideoExporter.mappedPosePoint(
            for: CGPoint(x: 0.2, y: 0.8),
            renderSize: renderSize,
            isRecordedLive: true,
            flipXAxis: true
        )
        // flippedY = 0.2 -> rotatedX = 0.2 -> flipX -> 0.8 -> x = 864
        // rotatedY = 0.2 (SwiftUI top-left) -> CA bottom-left = 1.0 - 0.2 = 0.8 -> y = 1536
        XCTAssertEqual(point.x, 864, accuracy: 0.01)
        XCTAssertEqual(point.y, 1536, accuracy: 0.01)
    }

    func testSkeletonBoneSegmentsFiltersLowConfidenceJoints() {
        let renderSize = CGSize(width: 1000, height: 2000)
        let pose = PoseDetectionResult(
            keypoints: [
                PoseKeypoint(name: "leftShoulder", position: CGPoint(x: 0.4, y: 0.7), confidence: 0.9),
                PoseKeypoint(name: "leftHip", position: CGPoint(x: 0.45, y: 0.5), confidence: 0.85),
                PoseKeypoint(name: "leftKnee", position: CGPoint(x: 0.45, y: 0.3), confidence: 0.8),
                // Below default 0.3 threshold: should NOT create a leftKnee -> leftAnkle segment
                PoseKeypoint(name: "leftAnkle", position: CGPoint(x: 0.45, y: 0.1), confidence: 0.2)
            ],
            frameIndex: 0
        )

        let segments = ShareVideoExporter.skeletonBoneSegments(
            for: pose,
            renderSize: renderSize,
            isRecordedLive: false
        )

        XCTAssertEqual(segments.count, 2)
        XCTAssertTrue(segments.contains { $0.startJoint == "leftShoulder" && $0.endJoint == "leftHip" })
        XCTAssertTrue(segments.contains { $0.startJoint == "leftHip" && $0.endJoint == "leftKnee" })
        XCTAssertFalse(segments.contains { $0.endJoint == "leftAnkle" })

        if let torso = segments.first(where: { $0.startJoint == "leftShoulder" }) {
            XCTAssertEqual(torso.startPoint.x, 400, accuracy: 0.01)
            XCTAssertEqual(torso.startPoint.y, 1400, accuracy: 0.01)
            XCTAssertEqual(torso.endPoint.x, 450, accuracy: 0.01)
            XCTAssertEqual(torso.endPoint.y, 1000, accuracy: 0.01)
        } else {
            XCTFail("Expected leftShoulder -> leftHip segment")
        }

        let joints = ShareVideoExporter.skeletonJointPoints(
            for: pose,
            renderSize: renderSize,
            isRecordedLive: false
        )
        XCTAssertEqual(joints.count, 3)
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
            analysisResult: AnalysisResult(score: 88.2, feedback: [], analysisSummary: summary)
        )

        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.eyebrow, "MOVEAI")
        XCTAssertEqual(hud.movementTitle, "SQUAT")
        XCTAssertEqual(hud.scoreText, "88")
        XCTAssertEqual(hud.summaryText, "3/3 GOOD")
        XCTAssertEqual(hud.watermarkText, "moveai.app")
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
            analysisResult: AnalysisResult(score: 86, feedback: [])
        )

        let hud = ShareVideoExporter.hudBadgeMetadata(for: session)
        XCTAssertEqual(hud.movementTitle, "RUNNING")
        XCTAssertEqual(hud.scoreText, "86")
        XCTAssertEqual(hud.summaryText, "ELITE FORM")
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

    // MARK: - Pose KeyTime Synchronization

    func testNormalizedPoseKeyTimesWithRelativeTimestamps() {
        let poses = [
            PoseDetectionResult(keypoints: [], frameIndex: 0, timestamp: Date(timeIntervalSince1970: 0.0)),
            PoseDetectionResult(keypoints: [], frameIndex: 1, timestamp: Date(timeIntervalSince1970: 0.5)),
            PoseDetectionResult(keypoints: [], frameIndex: 2, timestamp: Date(timeIntervalSince1970: 1.0))
        ]
        let keyTimes = ShareVideoExporter.normalizedPoseKeyTimes(for: poses, videoDuration: 2.0)
        XCTAssertEqual(keyTimes.count, 3)
        XCTAssertEqual(keyTimes[0], 0.0, accuracy: 0.001)
        XCTAssertEqual(keyTimes[1], 0.25, accuracy: 0.001)
        XCTAssertEqual(keyTimes[2], 0.50, accuracy: 0.001)
    }

    func testNormalizedPoseKeyTimesWithWallClockTimestamps() {
        let base: TimeInterval = 1_735_689_600
        let poses = [
            PoseDetectionResult(keypoints: [], frameIndex: 0, timestamp: Date(timeIntervalSince1970: base)),
            PoseDetectionResult(keypoints: [], frameIndex: 1, timestamp: Date(timeIntervalSince1970: base + 1.0)),
            PoseDetectionResult(keypoints: [], frameIndex: 2, timestamp: Date(timeIntervalSince1970: base + 2.0))
        ]
        let keyTimes = ShareVideoExporter.normalizedPoseKeyTimes(for: poses, videoDuration: 4.0)
        XCTAssertEqual(keyTimes[0], 0.0, accuracy: 0.001)
        XCTAssertEqual(keyTimes[1], 0.25, accuracy: 0.001)
        XCTAssertEqual(keyTimes[2], 0.50, accuracy: 0.001)
    }

    func testNormalizedPoseKeyTimesFallsBackToUniformWhenTimestampsEqual() {
        let fixed = Date(timeIntervalSince1970: 1_735_689_600)
        let poses = (0..<4).map { PoseDetectionResult(keypoints: [], frameIndex: $0, timestamp: fixed) }
        let keyTimes = ShareVideoExporter.normalizedPoseKeyTimes(for: poses, videoDuration: 2.0)
        XCTAssertEqual(keyTimes, [0.0, 0.25, 0.5, 0.75])
    }

    func testNormalizedPoseKeyTimesFallsBackToUniformForWholeSecondTimestamps() {
        // Sidecars from older builds: 30 fps poses with fractional seconds dropped.
        let poses = (0..<60).map {
            PoseDetectionResult(keypoints: [], frameIndex: $0, timestamp: Date(timeIntervalSince1970: Double($0 / 30)))
        }
        let keyTimes = ShareVideoExporter.normalizedPoseKeyTimes(for: poses, videoDuration: 2.0)
        XCTAssertEqual(keyTimes[15], 0.25, accuracy: 0.001)
        XCTAssertEqual(Set(keyTimes).count, 60)
    }

    func testDiscreteKeyTimesHaveOneMoreEntryThanPosesAndEndAtOne() {
        let poses = (0..<3).map {
            PoseDetectionResult(keypoints: [], frameIndex: $0, timestamp: Date(timeIntervalSince1970: Double($0) * 0.5))
        }
        let keyTimes = ShareVideoExporter.discreteKeyTimes(for: poses, videoDuration: 2.0)
        XCTAssertEqual(keyTimes, [0.0, 0.25, 0.5, 1.0])
        XCTAssertTrue(ShareVideoExporter.discreteKeyTimes(for: [], videoDuration: 2.0).isEmpty)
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

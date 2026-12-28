//
//  ShareVideoExporter.swift
//  MoveAI
//
//  Native on-device highlight clip exporter: renders an oriented MP4 with a
//  WHOOP × Strava dark-athletic HUD watermark and time-synchronized cyan pose
//  skeleton overlay via AVVideoCompositionCoreAnimationTool.
//

import AVFoundation
import CoreGraphics
import Foundation
import QuartzCore
import UIKit

enum ShareVideoExportError: LocalizedError, Equatable {
    case missingVideoFile(URL)
    case missingVideoTrack
    case invalidRenderSize
    case exportSessionCreationFailed
    case exportFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .missingVideoFile:
            return "The recorded video file could not be found on this device."
        case .missingVideoTrack:
            return "This clip does not contain a readable video track."
        case .invalidRenderSize:
            return "Unable to determine valid video dimensions for export."
        case .exportSessionCreationFailed:
            return "Could not initialize the on-device video exporter."
        case .exportFailed(let reason):
            return "Highlight export failed: \(reason)"
        case .cancelled:
            return "Highlight export was cancelled."
        }
    }
}

struct ShareVideoHUDMetadata: Equatable {
    let eyebrow: String
    let movementTitle: String
    let scoreText: String?
    let scoreValue: Double?
    let summaryText: String
    let watermarkText: String
}

struct SkeletonBoneSegment: Equatable {
    let startJoint: String
    let endJoint: String
    let startPoint: CGPoint
    let endPoint: CGPoint
}

enum ShareVideoExporter {
    /// Skeleton topology matching `PoseOverlayView` / `SkeletonView`.
    static let skeletonConnections: [(String, String)] = [
        // Head and neck
        ("nose", "leftEye"),
        ("nose", "rightEye"),
        ("leftEye", "leftEar"),
        ("rightEye", "rightEar"),
        ("leftEar", "neck"),
        ("rightEar", "neck"),

        // Torso
        ("neck", "leftShoulder"),
        ("neck", "rightShoulder"),
        ("leftShoulder", "leftElbow"),
        ("rightShoulder", "rightElbow"),
        ("leftElbow", "leftWrist"),
        ("rightElbow", "rightWrist"),

        // Core
        ("leftShoulder", "leftHip"),
        ("rightShoulder", "rightHip"),
        ("leftHip", "rightHip"),

        // Legs
        ("leftHip", "leftKnee"),
        ("rightHip", "rightKnee"),
        ("leftKnee", "leftAnkle"),
        ("rightKnee", "rightAnkle"),
        ("leftAnkle", "leftHeel"),
        ("rightAnkle", "rightHeel"),
        ("leftHeel", "leftFootIndex"),
        ("rightHeel", "rightFootIndex")
    ]

    // Palette constants matching CoachTheme (WHOOP × Strava dark athletic)
    private static let obsidianColor = UIColor(red: 0.04, green: 0.047, blue: 0.063, alpha: 0.86)   // #0A0C10
    private static let cyanColor = UIColor(red: 0.13, green: 0.83, blue: 0.93, alpha: 1.0)         // #22D3EE
    private static let successColor = UIColor(red: 0.13, green: 0.77, blue: 0.37, alpha: 1.0)      // #22C55E
    private static let warningColor = UIColor(red: 0.96, green: 0.62, blue: 0.04, alpha: 1.0)      // #F59E0B
    private static let dangerColor = UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1.0)       // #EF4444
    private static let borderWhite = UIColor(white: 1.0, alpha: 0.16)

    // MARK: - Pure Testable Helpers

    /// Computes the display-oriented render size after applying a video track's `preferredTransform`.
    /// Handles 0°, 90°, 180°, 270°, and mirrored transforms consistently.
    static func orientedRenderSize(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform
    ) -> CGSize {
        guard naturalSize.width > 0, naturalSize.height > 0 else {
            return .zero
        }
        let transformed = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        return CGSize(
            width: abs(transformed.width).rounded(),
            height: abs(transformed.height).rounded()
        )
    }

    /// Returns a video layer instruction transform that rotates/orients the track
    /// and shifts its bounding box cleanly onto `(0, 0)` of `orientedRenderSize`.
    static func normalizedVideoTransform(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform
    ) -> CGAffineTransform {
        guard naturalSize.width > 0, naturalSize.height > 0 else {
            return preferredTransform
        }
        let transformed = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let translation = CGAffineTransform(translationX: -transformed.minX, y: -transformed.minY)
        return preferredTransform.concatenating(translation)
    }

    /// Maps a Vision-normalized keypoint `(0...1, bottom-left origin)` into Core Animation
    /// video overlay coordinates `(0...renderSize, bottom-left origin)`, matching `VideoPlayerView`
    /// and `PoseOverlayView` orientation rules for both uploaded and live-recorded clips.
    static func mappedPosePoint(
        for visionPoint: CGPoint,
        renderSize: CGSize,
        isRecordedLive: Bool,
        flipXAxis: Bool = true
    ) -> CGPoint {
        let flippedY = 1.0 - visionPoint.y

        let swiftUINormX: CGFloat
        let swiftUINormY: CGFloat

        if !isRecordedLive {
            // Uploaded video: Vision frames are already oriented with appliesPreferredTrackTransform.
            swiftUINormX = visionPoint.x
            swiftUINormY = flippedY
        } else {
            // Live camera recording: matches PoseOverlayView's 90-degree rotation + playback X-flip.
            let rotatedX = flippedY
            let rotatedY = visionPoint.x
            swiftUINormX = flipXAxis ? (1.0 - rotatedX) : rotatedX
            swiftUINormY = rotatedY
        }

        // Convert SwiftUI top-left normalized Y back to Core Animation bottom-left Y.
        let caNormY = 1.0 - swiftUINormY
        return CGPoint(
            x: swiftUINormX * renderSize.width,
            y: caNormY * renderSize.height
        )
    }

    /// Builds Core Animation coordinate bone segments for a single pose frame.
    static func skeletonBoneSegments(
        for pose: PoseDetectionResult,
        renderSize: CGSize,
        isRecordedLive: Bool = false,
        minimumConfidence: Float = 0.3
    ) -> [SkeletonBoneSegment] {
        guard renderSize.width > 0, renderSize.height > 0 else { return [] }

        var byName: [String: PoseKeypoint] = [:]
        byName.reserveCapacity(pose.keypoints.count)
        for kp in pose.keypoints where kp.confidence > minimumConfidence {
            byName[kp.name] = kp
        }

        var segments: [SkeletonBoneSegment] = []
        segments.reserveCapacity(skeletonConnections.count)

        for (startJoint, endJoint) in skeletonConnections {
            guard let startKP = byName[startJoint], let endKP = byName[endJoint] else {
                continue
            }
            let startPt = mappedPosePoint(
                for: startKP.position,
                renderSize: renderSize,
                isRecordedLive: isRecordedLive
            )
            let endPt = mappedPosePoint(
                for: endKP.position,
                renderSize: renderSize,
                isRecordedLive: isRecordedLive
            )
            segments.append(
                SkeletonBoneSegment(
                    startJoint: startJoint,
                    endJoint: endJoint,
                    startPoint: startPt,
                    endPoint: endPt
                )
            )
        }

        return segments
    }

    /// Builds Core Animation coordinate joint centers for a single pose frame.
    static func skeletonJointPoints(
        for pose: PoseDetectionResult,
        renderSize: CGSize,
        isRecordedLive: Bool = false,
        minimumConfidence: Float = 0.3
    ) -> [CGPoint] {
        guard renderSize.width > 0, renderSize.height > 0 else { return [] }
        return pose.keypoints
            .filter { $0.confidence > minimumConfidence }
            .map {
                mappedPosePoint(
                    for: $0.position,
                    renderSize: renderSize,
                    isRecordedLive: isRecordedLive
                )
            }
    }

    /// Builds deterministic HUD copy & telemetry badge metadata for a session.
    static func hudBadgeMetadata(for session: Session) -> ShareVideoHUDMetadata {
        let movementTitle: String = {
            if session.movementType == .muayThai {
                if let technique = session.technique ?? session.analysisResult?.detectedTechnique {
                    return "MUAY THAI · \(technique.displayName.uppercased())"
                }
                return "MUAY THAI"
            }
            return session.movementType.displayName.uppercased()
        }()

        guard let result = session.analysisResult else {
            return ShareVideoHUDMetadata(
                eyebrow: "MOVEAI",
                movementTitle: movementTitle,
                scoreText: nil,
                scoreValue: nil,
                summaryText: "FORM CLIP",
                watermarkText: "moveai.app"
            )
        }

        let roundedScore = Int(result.score.rounded())
        let summaryText: String = {
            if let summary = AnalysisSummaryBuilder.buildLegacy(from: result), summary.totalUnits > 0 {
                switch summary.unitKind {
                case .rep:
                    return "\(summary.goodUnits)/\(summary.totalUnits) GOOD"
                case .strike:
                    return "\(summary.totalUnits) \(summary.totalUnits == 1 ? "STRIKE" : "STRIKES")"
                case .attempt:
                    return "\(summary.goodUnits)/\(summary.totalUnits) CLEAN"
                }
            }

            if result.score >= 85 { return "ELITE FORM" }
            if result.score >= 75 { return "SOLID FORM" }
            if result.score >= 60 { return "BUILDING" }
            return "FOCUS AREA"
        }()

        return ShareVideoHUDMetadata(
            eyebrow: "MOVEAI",
            movementTitle: movementTitle,
            scoreText: "\(roundedScore)",
            scoreValue: result.score,
            summaryText: summaryText,
            watermarkText: "moveai.app"
        )
    }

    /// Computes normalized keyTimes (`0.0 ... 1.0`) for synchronizing pose frames with video duration.
    static func normalizedPoseKeyTimes(
        for poses: [PoseDetectionResult],
        videoDuration: TimeInterval
    ) -> [Double] {
        guard !poses.isEmpty else { return [] }
        guard poses.count > 1, videoDuration > 0 else { return [0.0] }

        let rawTimes = poses.map { $0.timestamp.timeIntervalSince1970 }
        let firstTs = rawTimes.first ?? 0
        let lastTs = rawTimes.last ?? 0
        let span = lastTs - firstTs

        // Pose files saved by older builds rounded timestamps to whole seconds, which
        // would step the skeleton once per second. Fall back to even spacing for those.
        let hasDistinctTimestamps = Set(rawTimes).count * 2 > poses.count
        let useTimestamps = hasDistinctTimestamps && span > 0.05 && span <= videoDuration * 1.25
        let isRelativeEpoch = firstTs >= 0 && firstTs < videoDuration

        var result: [Double] = []
        result.reserveCapacity(poses.count)
        var previous: Double = -1.0

        for (index, rawTs) in rawTimes.enumerated() {
            let normalized: Double
            if useTimestamps {
                let elapsed = isRelativeEpoch ? rawTs : (rawTs - firstTs)
                normalized = min(max(elapsed / videoDuration, 0.0), 1.0)
            } else {
                normalized = Double(index) / Double(poses.count)
            }

            let clamped = index == 0 ? 0.0 : max(previous, normalized)
            result.append(clamped)
            previous = clamped
        }

        return result
    }

    /// Key times for a `.discrete` keyframe animation. Core Animation requires one more
    /// key time than values, ending at `1.0`, and ignores the array otherwise.
    static func discreteKeyTimes(
        for poses: [PoseDetectionResult],
        videoDuration: TimeInterval
    ) -> [Double] {
        let starts = normalizedPoseKeyTimes(for: poses, videoDuration: videoDuration)
        return starts.isEmpty ? [] : starts + [1.0]
    }

    // MARK: - Highlight Video Export

    /// Renders a share-ready `.mp4` highlight clip into `FileManager.default.temporaryDirectory`
    /// with MoveAI HUD watermark and (when available) a synchronized cyan pose skeleton overlay.
    static func exportHighlightVideo(for session: Session) async throws -> URL {
        guard FileManager.default.fileExists(atPath: session.videoURL.path) else {
            throw ShareVideoExportError.missingVideoFile(session.videoURL)
        }

        let asset = AVURLAsset(url: session.videoURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let sourceVideoTrack = videoTracks.first else {
            throw ShareVideoExportError.missingVideoTrack
        }

        let duration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)
        guard durationSeconds.isFinite, durationSeconds > 0 else {
            throw ShareVideoExportError.invalidRenderSize
        }

        let naturalSize = try await sourceVideoTrack.load(.naturalSize)
        let preferredTransform = try await sourceVideoTrack.load(.preferredTransform)
        let nominalFPS = try await sourceVideoTrack.load(.nominalFrameRate)

        let rawRenderSize = orientedRenderSize(
            naturalSize: naturalSize,
            preferredTransform: preferredTransform
        )
        guard rawRenderSize.width >= 2, rawRenderSize.height >= 2 else {
            throw ShareVideoExportError.invalidRenderSize
        }

        // H.264 / HEVC encoders require even pixel dimensions.
        let renderSize = CGSize(
            width: CGFloat(max(2, Int(rawRenderSize.width) & ~1)),
            height: CGFloat(max(2, Int(rawRenderSize.height) & ~1))
        )

        let composition = AVMutableComposition()
        guard let compVideoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw ShareVideoExportError.missingVideoTrack
        }

        let timeRange = CMTimeRange(start: .zero, duration: duration)
        try compVideoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: .zero)

        // Preserve original audio if present.
        if let sourceAudioTrack = try? await asset.loadTracks(withMediaType: .audio).first,
           let compAudioTrack = composition.addMutableTrack(
               withMediaType: .audio,
               preferredTrackID: kCMPersistentTrackID_Invalid
           ) {
            try? compAudioTrack.insertTimeRange(timeRange, of: sourceAudioTrack, at: .zero)
        }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        let clampedFPS = max(24, min(60, Int((nominalFPS > 0 ? nominalFPS : 30).rounded())))
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(clampedFPS))

        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = timeRange

        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: compVideoTrack)
        let normalizedTransform = normalizedVideoTransform(
            naturalSize: naturalSize,
            preferredTransform: preferredTransform
        )
        layerInstruction.setTransform(normalizedTransform, at: .zero)
        instruction.layerInstructions = [layerInstruction]
        videoComposition.instructions = [instruction]

        let parentLayer = buildCompositionLayerTree(
            renderSize: renderSize,
            duration: durationSeconds,
            session: session
        )
        let videoLayer = parentLayer.sublayers?.first ?? CALayer()

        videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
            postProcessingAsVideoLayer: videoLayer,
            in: parentLayer
        )

        let slug = session.movementType.rawValue.replacingOccurrences(of: "_", with: "-")
        let filename = "MoveAI-\(slug)-\(UUID().uuidString.prefix(8)).mp4"
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) ?? AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetMediumQuality
        ) else {
            throw ShareVideoExportError.exportSessionCreationFailed
        }

        exportSession.videoComposition = videoComposition
        exportSession.shouldOptimizeForNetworkUse = true

        do {
            try await exportSession.export(to: outputURL, as: .mp4)
            return outputURL
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: outputURL)
            throw ShareVideoExportError.cancelled
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            Log.video.error("ShareVideoExporter failed: \(error.localizedDescription, privacy: .public)")
            throw ShareVideoExportError.exportFailed(error.localizedDescription)
        }
    }

    // MARK: - Core Animation Overlay Construction

    private static func buildCompositionLayerTree(
        renderSize: CGSize,
        duration: TimeInterval,
        session: Session
    ) -> CALayer {
        let bounds = CGRect(origin: .zero, size: renderSize)

        let parentLayer = CALayer()
        parentLayer.frame = bounds
        parentLayer.masksToBounds = true

        let videoLayer = CALayer()
        videoLayer.frame = bounds
        parentLayer.addSublayer(videoLayer)

        let overlayLayer = CALayer()
        overlayLayer.frame = bounds

        // 1. Synchronized pose skeleton overlay (if poseData is available)
        if let poseData = session.poseData, !poseData.isEmpty {
            let skeletonContainer = buildSkeletonOverlayLayer(
                poseData: poseData,
                renderSize: renderSize,
                duration: duration,
                isRecordedLive: session.isRecordedLive
            )
            overlayLayer.addSublayer(skeletonContainer)
        }

        // 2. Top gradient scrim for HUD legibility
        let scrimHeight = max(120, renderSize.height * 0.16)
        let topScrim = CAGradientLayer()
        topScrim.frame = CGRect(
            x: 0,
            y: renderSize.height - scrimHeight,
            width: renderSize.width,
            height: scrimHeight
        )
        topScrim.colors = [
            UIColor(red: 0.04, green: 0.047, blue: 0.063, alpha: 0.62).cgColor,
            UIColor(red: 0.04, green: 0.047, blue: 0.063, alpha: 0.0).cgColor
        ]
        // Core Animation bottom-left origin: y=1 is top, y=0 is bottom.
        topScrim.startPoint = CGPoint(x: 0.5, y: 1.0)
        topScrim.endPoint = CGPoint(x: 0.5, y: 0.0)
        overlayLayer.addSublayer(topScrim)

        // 3. MoveAI HUD watermark pills
        let hud = hudBadgeMetadata(for: session)
        let shortEdge = min(renderSize.width, renderSize.height)
        let uiScale = max(0.55, min(1.8, shortEdge / 1080.0))
        let horizontalMargin = (36.0 * uiScale).rounded()
        let topMargin = max(40.0 * uiScale, renderSize.height * 0.04).rounded()
        let bottomMargin = max(34.0 * uiScale, renderSize.height * 0.032).rounded()

        if let leftBadge = renderTopLeftPillImage(metadata: hud, scale: uiScale) {
            let leftLayer = CALayer()
            leftLayer.contents = leftBadge.cgImage
            leftLayer.contentsGravity = .resizeAspect
            leftLayer.frame = CGRect(
                x: horizontalMargin,
                y: renderSize.height - topMargin - leftBadge.size.height,
                width: leftBadge.size.width,
                height: leftBadge.size.height
            )
            overlayLayer.addSublayer(leftLayer)
        }

        if let rightBadge = renderTopRightPillImage(metadata: hud, scale: uiScale) {
            let rightLayer = CALayer()
            rightLayer.contents = rightBadge.cgImage
            rightLayer.contentsGravity = .resizeAspect
            rightLayer.frame = CGRect(
                x: renderSize.width - horizontalMargin - rightBadge.size.width,
                y: renderSize.height - topMargin - rightBadge.size.height,
                width: rightBadge.size.width,
                height: rightBadge.size.height
            )
            overlayLayer.addSublayer(rightLayer)
        }

        if let watermark = renderBottomWatermarkImage(text: hud.watermarkText, scale: uiScale) {
            let watermarkLayer = CALayer()
            watermarkLayer.contents = watermark.cgImage
            watermarkLayer.contentsGravity = .resizeAspect
            watermarkLayer.frame = CGRect(
                x: renderSize.width - horizontalMargin - watermark.size.width,
                y: bottomMargin,
                width: watermark.size.width,
                height: watermark.size.height
            )
            overlayLayer.addSublayer(watermarkLayer)
        }

        parentLayer.addSublayer(overlayLayer)
        return parentLayer
    }

    private static func buildSkeletonOverlayLayer(
        poseData: [PoseDetectionResult],
        renderSize: CGSize,
        duration: TimeInterval,
        isRecordedLive: Bool
    ) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: renderSize)

        // Cap animation keyframes for long clips to stay lightweight while staying smooth.
        let maxKeyframes = 900
        let sampledPoses: [PoseDetectionResult]
        if poseData.count > maxKeyframes {
            let step = Double(poseData.count) / Double(maxKeyframes)
            sampledPoses = (0..<maxKeyframes).map { idx in
                poseData[min(poseData.count - 1, Int(Double(idx) * step))]
            }
        } else {
            sampledPoses = poseData
        }

        let shortEdge = min(renderSize.width, renderSize.height)
        let uiScale = max(0.6, min(2.0, shortEdge / 1080.0))
        let boneWidth = max(2.5, 5.5 * uiScale)
        let glowWidth = boneWidth * 2.4
        let jointRadius = max(3.5, 6.5 * uiScale)

        let keyTimes = discreteKeyTimes(for: sampledPoses, videoDuration: duration)
            .map { NSNumber(value: $0) }

        var bonePaths: [CGPath] = []
        var jointPaths: [CGPath] = []
        bonePaths.reserveCapacity(sampledPoses.count)
        jointPaths.reserveCapacity(sampledPoses.count)

        for pose in sampledPoses {
            let bonePath = CGMutablePath()
            for segment in skeletonBoneSegments(
                for: pose,
                renderSize: renderSize,
                isRecordedLive: isRecordedLive
            ) {
                bonePath.move(to: segment.startPoint)
                bonePath.addLine(to: segment.endPoint)
            }
            bonePaths.append(bonePath)

            let jointPath = CGMutablePath()
            for point in skeletonJointPoints(
                for: pose,
                renderSize: renderSize,
                isRecordedLive: isRecordedLive
            ) {
                let dotRect = CGRect(
                    x: point.x - jointRadius,
                    y: point.y - jointRadius,
                    width: jointRadius * 2,
                    height: jointRadius * 2
                )
                jointPath.addEllipse(in: dotRect)
            }
            jointPaths.append(jointPath)
        }

        // Soft electric cyan underglow
        let glowLayer = CAShapeLayer()
        glowLayer.frame = container.bounds
        glowLayer.fillColor = nil
        glowLayer.strokeColor = cyanColor.withAlphaComponent(0.28).cgColor
        glowLayer.lineWidth = glowWidth
        glowLayer.lineCap = .round
        glowLayer.lineJoin = .round
        glowLayer.path = bonePaths.first

        // Crisp electric cyan bones
        let bonesLayer = CAShapeLayer()
        bonesLayer.frame = container.bounds
        bonesLayer.fillColor = nil
        bonesLayer.strokeColor = cyanColor.withAlphaComponent(0.95).cgColor
        bonesLayer.lineWidth = boneWidth
        bonesLayer.lineCap = .round
        bonesLayer.lineJoin = .round
        bonesLayer.path = bonePaths.first

        // Crisp cyan joints with bright white rim
        let jointsLayer = CAShapeLayer()
        jointsLayer.frame = container.bounds
        jointsLayer.fillColor = cyanColor.cgColor
        jointsLayer.strokeColor = UIColor.white.withAlphaComponent(0.9).cgColor
        jointsLayer.lineWidth = max(1.2, 2.0 * uiScale)
        jointsLayer.path = jointPaths.first

        if sampledPoses.count > 1 {
            let boneAnimation = CAKeyframeAnimation(keyPath: "path")
            boneAnimation.values = bonePaths
            boneAnimation.keyTimes = keyTimes
            boneAnimation.calculationMode = .discrete
            boneAnimation.beginTime = AVCoreAnimationBeginTimeAtZero
            boneAnimation.duration = duration
            boneAnimation.isRemovedOnCompletion = false
            boneAnimation.fillMode = .forwards

            glowLayer.add(boneAnimation, forKey: "moveai.skeleton.glow")
            bonesLayer.add(boneAnimation, forKey: "moveai.skeleton.bones")

            let jointAnimation = CAKeyframeAnimation(keyPath: "path")
            jointAnimation.values = jointPaths
            jointAnimation.keyTimes = keyTimes
            jointAnimation.calculationMode = .discrete
            jointAnimation.beginTime = AVCoreAnimationBeginTimeAtZero
            jointAnimation.duration = duration
            jointAnimation.isRemovedOnCompletion = false
            jointAnimation.fillMode = .forwards

            jointsLayer.add(jointAnimation, forKey: "moveai.skeleton.joints")
        }

        container.addSublayer(glowLayer)
        container.addSublayer(bonesLayer)
        container.addSublayer(jointsLayer)
        return container
    }

    // MARK: - Crisp HUD Badge Renderers

    private static func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
    }

    private static func scoreUIColor(for score: Double) -> UIColor {
        if score >= 80 { return successColor }
        if score >= 60 { return warningColor }
        return dangerColor
    }

    private static func renderTopLeftPillImage(
        metadata: ShareVideoHUDMetadata,
        scale: CGFloat
    ) -> UIImage? {
        let padX = 24.0 * scale
        let padY = 16.0 * scale
        let dotSize = 10.0 * scale
        let dotSpacing = 10.0 * scale
        let lineSpacing = 4.0 * scale

        let eyebrowFont = roundedFont(size: 18.0 * scale, weight: .black)
        let titleFont = roundedFont(size: 26.0 * scale, weight: .bold)

        let eyebrowAttr: [NSAttributedString.Key: Any] = [
            .font: eyebrowFont,
            .foregroundColor: cyanColor,
            .kern: 2.2 * scale
        ]
        let titleAttr: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: UIColor.white,
            .kern: 0.6 * scale
        ]

        let eyebrowNS = NSAttributedString(string: metadata.eyebrow, attributes: eyebrowAttr)
        let titleNS = NSAttributedString(string: metadata.movementTitle, attributes: titleAttr)

        let eyebrowSize = eyebrowNS.size()
        let titleSize = titleNS.size()

        let topRowWidth = dotSize + dotSpacing + eyebrowSize.width
        let contentWidth = min(560.0 * scale, max(topRowWidth, titleSize.width))
        let pillWidth = (contentWidth + padX * 2).rounded(.up)
        let pillHeight = (eyebrowSize.height + lineSpacing + titleSize.height + padY * 2).rounded(.up)
        let size = CGSize(width: pillWidth, height: pillHeight)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let cornerRadius = 22.0 * scale
            let pillPath = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: cornerRadius)

            obsidianColor.setFill()
            pillPath.fill()

            borderWhite.setStroke()
            pillPath.lineWidth = max(1.5, 2.0 * scale)
            pillPath.stroke()

            // Electric cyan telemetry dot
            let dotRect = CGRect(
                x: padX,
                y: padY + (eyebrowSize.height - dotSize) / 2.0,
                width: dotSize,
                height: dotSize
            )
            cyanColor.setFill()
            UIBezierPath(ovalIn: dotRect).fill()

            eyebrowNS.draw(at: CGPoint(x: padX + dotSize + dotSpacing, y: padY))

            let titleRect = CGRect(
                x: padX,
                y: padY + eyebrowSize.height + lineSpacing,
                width: contentWidth,
                height: titleSize.height
            )
            titleNS.draw(with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
    }

    private static func renderTopRightPillImage(
        metadata: ShareVideoHUDMetadata,
        scale: CGFloat
    ) -> UIImage? {
        let padX = 22.0 * scale
        let padY = 14.0 * scale
        let ringSize = 62.0 * scale
        let ringStroke = 5.5 * scale
        let spacing = 16.0 * scale

        let labelFont = roundedFont(size: 16.0 * scale, weight: .bold)
        let summaryFont = roundedFont(size: 22.0 * scale, weight: .black)

        let labelAttr: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .foregroundColor: UIColor(white: 1.0, alpha: 0.62),
            .kern: 1.4 * scale
        ]
        let summaryColor = metadata.scoreValue.map(scoreUIColor(for:)) ?? cyanColor
        let summaryAttr: [NSAttributedString.Key: Any] = [
            .font: summaryFont,
            .foregroundColor: summaryColor,
            .kern: 1.0 * scale
        ]

        let labelNS = NSAttributedString(string: "FORM SCORE", attributes: labelAttr)
        let summaryNS = NSAttributedString(string: metadata.summaryText, attributes: summaryAttr)

        let textColumnWidth = max(labelNS.size().width, summaryNS.size().width)
        let textColumnHeight = labelNS.size().height + 4.0 * scale + summaryNS.size().height

        let hasScore = metadata.scoreText != nil && metadata.scoreValue != nil
        let innerHeight = max(hasScore ? ringSize : 0, textColumnHeight)
        let innerWidth = (hasScore ? ringSize + spacing : 0) + textColumnWidth

        let size = CGSize(
            width: (innerWidth + padX * 2).rounded(.up),
            height: (innerHeight + padY * 2).rounded(.up)
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let rect = CGRect(origin: .zero, size: size)
            let cornerRadius = 22.0 * scale
            let pillPath = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: cornerRadius)

            obsidianColor.setFill()
            pillPath.fill()

            borderWhite.setStroke()
            pillPath.lineWidth = max(1.5, 2.0 * scale)
            pillPath.stroke()

            var textOriginX = padX

            if let scoreText = metadata.scoreText, let scoreValue = metadata.scoreValue {
                let ringOriginY = (size.height - ringSize) / 2.0
                let ringCenter = CGPoint(x: padX + ringSize / 2.0, y: ringOriginY + ringSize / 2.0)
                let radius = (ringSize - ringStroke) / 2.0

                // Track ring
                let trackPath = UIBezierPath(
                    arcCenter: ringCenter,
                    radius: radius,
                    startAngle: 0,
                    endAngle: .pi * 2,
                    clockwise: true
                )
                UIColor(white: 1.0, alpha: 0.14).setStroke()
                trackPath.lineWidth = ringStroke
                trackPath.stroke()

                // Progress arc
                let progress = max(0.0, min(1.0, scoreValue / 100.0))
                let startAngle = -CGFloat.pi / 2.0
                let endAngle = startAngle + CGFloat(progress) * .pi * 2.0
                let arcPath = UIBezierPath(
                    arcCenter: ringCenter,
                    radius: radius,
                    startAngle: startAngle,
                    endAngle: endAngle,
                    clockwise: true
                )
                scoreUIColor(for: scoreValue).setStroke()
                arcPath.lineWidth = ringStroke
                arcPath.lineCapStyle = .round
                arcPath.stroke()

                // Tabular score number
                let scoreFont = roundedFont(size: 24.0 * scale, weight: .black)
                let scoreNS = NSAttributedString(
                    string: scoreText,
                    attributes: [
                        .font: scoreFont,
                        .foregroundColor: UIColor.white
                    ]
                )
                let scoreSize = scoreNS.size()
                scoreNS.draw(
                    at: CGPoint(
                        x: ringCenter.x - scoreSize.width / 2.0,
                        y: ringCenter.y - scoreSize.height / 2.0
                    )
                )

                textOriginX += ringSize + spacing
            }

            let textOriginY = (size.height - textColumnHeight) / 2.0
            labelNS.draw(at: CGPoint(x: textOriginX, y: textOriginY))
            summaryNS.draw(at: CGPoint(x: textOriginX, y: textOriginY + labelNS.size().height + 4.0 * scale))
        }
    }

    private static func renderBottomWatermarkImage(
        text: String,
        scale: CGFloat
    ) -> UIImage? {
        let padX = 18.0 * scale
        let padY = 10.0 * scale
        let font = roundedFont(size: 20.0 * scale, weight: .semibold)
        let attr: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(white: 1.0, alpha: 0.88),
            .kern: 0.8 * scale
        ]
        let textNS = NSAttributedString(string: text, attributes: attr)
        let textSize = textNS.size()

        let dotSize = 8.0 * scale
        let dotSpacing = 8.0 * scale
        let size = CGSize(
            width: (padX * 2 + dotSize + dotSpacing + textSize.width).rounded(.up),
            height: (padY * 2 + textSize.height).rounded(.up)
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let rect = CGRect(origin: .zero, size: size)
            let pillPath = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: size.height / 2.0)

            UIColor(red: 0.04, green: 0.047, blue: 0.063, alpha: 0.68).setFill()
            pillPath.fill()

            UIColor(white: 1.0, alpha: 0.14).setStroke()
            pillPath.lineWidth = max(1.2, 1.5 * scale)
            pillPath.stroke()

            let dotRect = CGRect(
                x: padX,
                y: (size.height - dotSize) / 2.0,
                width: dotSize,
                height: dotSize
            )
            cyanColor.setFill()
            UIBezierPath(ovalIn: dotRect).fill()

            textNS.draw(at: CGPoint(x: padX + dotSize + dotSpacing, y: padY))
        }
    }
}

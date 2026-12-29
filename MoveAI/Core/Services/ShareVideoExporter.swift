//
//  ShareVideoExporter.swift
//  MoveAI
//
//  Renders a clip to share: the video with the body drawn on it as in Review,
//  plus the movement and score in the top corners.
//

import AVFoundation
import CoreGraphics
import Foundation
import QuartzCore
import SwiftUI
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
}

/// The body as drawn from one moment of the exported clip until the next.
struct ShareVideoPoseFrame {
    /// 0...1 over the length of the clip.
    let keyTime: Double
    /// Empty when nobody is in the picture.
    let limbs: [PoseLimb]
}

enum ShareVideoExporter {
    private static let obsidianColor = UIColor(red: 0.04, green: 0.047, blue: 0.063, alpha: 0.86)   // #0A0C10
    private static let markColor = UIColor.white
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
                summaryText: "FORM CLIP"
            )
        }

        guard let score = result.reliableScore else {
            return ShareVideoHUDMetadata(
                eyebrow: "MOVEAI",
                movementTitle: movementTitle,
                scoreText: nil,
                scoreValue: nil,
                summaryText: "NO SCORE"
            )
        }
        let roundedScore = Int(score.rounded())
        let summaryText = ShareWording.count(AnalysisSummaryBuilder.buildLegacy(from: result))
            ?? ShareWording.grade(score)

        return ShareVideoHUDMetadata(
            eyebrow: "MOVEAI",
            movementTitle: movementTitle,
            scoreText: "\(roundedScore)",
            scoreValue: score,
            summaryText: summaryText
        )
    }

    /// What to draw on every frame of the exported clip: the same poses, at the same times and in the
    /// same lines, as over the video in Review.
    static func poseFrames(
        for poses: [PoseDetectionResult],
        isRecordedLive: Bool,
        renderSize: CGSize,
        duration: TimeInterval,
        frameRate: Double,
        frameTimes: VideoFrameTimes
    ) -> [ShareVideoPoseFrame] {
        guard !poses.isEmpty, duration > 0, frameRate > 0 else { return [] }
        let track = PoseTrack(poses: poses, isRecordedLive: isRecordedLive, duration: duration, frameTimes: frameTimes)
        let projection = PoseProjection(size: renderSize, isRecordedLive: isRecordedLive)
        let nearSide = BodySide.facingCamera(
            in: poses,
            isRecordedLive: isRecordedLive,
            aspectRatio: Double(renderSize.width / renderSize.height)
        )

        // Every frame, or every second or third one when the clip is minutes long.
        let step = (duration * frameRate / 3600).rounded(.up) / frameRate
        let count = max(1, Int((duration / step - 0.01).rounded(.up)))
        return (0..<count).map { index in
            let time = Double(index) * step
            let pose = track.pose(at: frameTimes.frameStart(at: time))
            return ShareVideoPoseFrame(
                // Half a frame early, so that rounding never shows a pose one frame late.
                keyTime: max(0, (time - 0.5 / frameRate) / duration),
                limbs: pose.map { PoseLimb.all(of: $0, nearSide: nearSide, in: projection) } ?? []
            )
        }
    }

    /// Key times for a `.discrete` keyframe animation. Core Animation requires one more
    /// key time than values, ending at `1.0`, and ignores the array otherwise.
    static func discreteKeyTimes(for frames: [ShareVideoPoseFrame]) -> [Double] {
        frames.isEmpty ? [] : frames.map(\.keyTime) + [1.0]
    }

    // MARK: - Highlight Video Export

    /// Renders a share-ready `.mp4` highlight clip into `FileManager.default.temporaryDirectory`
    /// with the movement and score on it, and the body drawn as in Review when there are poses.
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

        let poses = session.poseData ?? []
        var frameTimes = VideoFrameTimes()
        if nominalFPS > 0 { frameTimes.averageFrameRate = Double(nominalFPS) }
        if !poses.isEmpty {
            frameTimes.starts = (try? VideoFrameReader.frameStartTimes(asset: asset, videoTrack: sourceVideoTrack)) ?? []
        }
        let parentLayer = buildCompositionLayerTree(
            renderSize: renderSize,
            duration: durationSeconds,
            session: session,
            poseFrames: poseFrames(
                for: poses,
                isRecordedLive: session.isRecordedLive,
                renderSize: renderSize,
                duration: durationSeconds,
                frameRate: Double(clampedFPS),
                frameTimes: frameTimes
            )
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
        session: Session,
        poseFrames: [ShareVideoPoseFrame]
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

        // 1. The body
        if !poseFrames.isEmpty {
            overlayLayer.addSublayer(buildPoseLayer(poseFrames, renderSize: renderSize, duration: duration))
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

        parentLayer.addSublayer(overlayLayer)
        return parentLayer
    }

    static func buildPoseLayer(
        _ frames: [ShareVideoPoseFrame],
        renderSize: CGSize,
        duration: TimeInterval
    ) -> CALayer {
        let container = CALayer()
        container.frame = CGRect(origin: .zero, size: renderSize)

        // As wide as in Review, where the line is 4 points on a screen about 390 points wide.
        let lineWidth = min(renderSize.width, renderSize.height) * 4 / 390
        let radius = lineWidth * PoseLimb.dotScale
        // Core Animation counts up from the bottom here, the screen down from the top.
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: renderSize.height)
        let keyTimes = discreteKeyTimes(for: frames).map { NSNumber(value: $0) }

        func addLayer(_ path: (ShareVideoPoseFrame) -> CGPath, style: (CAShapeLayer) -> Void) {
            let layer = CAShapeLayer()
            layer.frame = container.bounds
            layer.lineCap = .round
            layer.lineJoin = .round
            style(layer)
            let paths = frames.map(path)
            layer.path = paths.first
            if paths.count > 1 {
                let animation = CAKeyframeAnimation(keyPath: "path")
                animation.values = paths
                animation.keyTimes = keyTimes
                animation.calculationMode = .discrete
                animation.beginTime = AVCoreAnimationBeginTimeAtZero
                animation.duration = duration
                animation.isRemovedOnCompletion = false
                animation.fillMode = .forwards
                layer.add(animation, forKey: "moveai.pose")
            }
            container.addSublayer(layer)
        }

        for isNear in [false, true] {
            addLayer { frame in
                let path = CGMutablePath()
                // Core Animation drops the whole animation when one of its paths has an empty part.
                for limb in frame.limbs where limb.isNear == isNear && !limb.path.isEmpty {
                    path.addPath(limb.path.cgPath, transform: flip)
                }
                return path
            } style: { layer in
                let look = PoseLimb(path: Path(), dots: [], isNear: isNear)
                layer.fillColor = nil
                layer.strokeColor = markColor.withAlphaComponent(look.opacity).cgColor
                layer.lineWidth = lineWidth * look.widthScale
            }
        }
        addLayer { frame in
            let path = CGMutablePath()
            for point in frame.limbs.flatMap(\.dots) {
                let center = point.applying(flip)
                path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }
            return path
        } style: { layer in
            layer.fillColor = markColor.cgColor
        }
        return container
    }

    // MARK: - Crisp HUD Badge Renderers

    private static func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let descriptor = base.fontDescriptor.withDesign(.default) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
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
            .foregroundColor: markColor,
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

            // Dot before the name
            let dotRect = CGRect(
                x: padX,
                y: padY + (eyebrowSize.height - dotSize) / 2.0,
                width: dotSize,
                height: dotSize
            )
            markColor.setFill()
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
        let summaryColor = markColor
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
                markColor.setStroke()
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
}

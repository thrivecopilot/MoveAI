//
//  VideoProcessor.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
import AVFoundation
import CoreVideo
import Vision
import UIKit

/// Service for processing uploaded videos to extract pose data
@MainActor
class VideoProcessor: ObservableObject {
    @Published var isProcessing = false
    @Published var progress: Double = 0.0
    @Published var currentStep: ProcessingStep = .idle

    private let poseAnalysisService = PoseAnalysisService()

    enum ProcessingStep {
        case idle
        case validating
        case extractingFrames
        case analyzingPoses
        case complete
    }

    nonisolated private static let targetFPS: Double = PoseTrack.importedSampleRate

    // MARK: - Main Processing Method

    /// Process a video file and extract pose data
    /// - Parameters:
    ///   - url: URL of the video file
    ///   - movementType: Type of movement being analyzed
    ///   - progressHandler: Optional callback for progress updates
    /// - Returns: MovementRecording with pose data
    func processVideo(
        _ url: URL,
        movementType: MovementType,
        technique: MuayThaiTechnique? = nil,
        fightStance: FightStance? = nil,
        progressHandler: ((Double) -> Void)? = nil
    ) async throws -> MovementRecording {
        isProcessing = true
        progress = 0.0
        defer {
            isProcessing = false
            currentStep = .idle
        }

        // Step 1: Validate video
        currentStep = .validating
        progress = 0.1
        progressHandler?(0.1)

        try VideoProcessingHelpers.validateVideo(at: url)

        guard VideoProcessingHelpers.isVideoFormatSupported(url) else {
            throw VideoProcessingError.unsupportedFormat
        }

        // Step 2: Load asset and get duration
        let asset = AVAsset(url: url)
        let duration = try await VideoProcessingHelpers.getVideoDuration(asset)
        let totalFrames = Int(duration * Self.targetFPS)

        // Step 3 & 4: Extract and process frames in streaming mode (memory efficient)
        currentStep = .extractingFrames
        progress = 0.2
        progressHandler?(0.2)

        // Reset pose analysis service
        poseAnalysisService.reset()

        let poseResults: [PoseDetectionResult]
        let forceLegacy = ProcessInfo.processInfo.environment["MOVEAI_USE_LEGACY_FRAME_EXTRACTION"] == "1"

        if forceLegacy {
            poseResults = try await extractPosesLegacy(
                asset: asset,
                duration: duration,
                totalFrames: totalFrames,
                progressHandler: progressHandler
            )
        } else {
            do {
                poseResults = try await extractPosesUsingAssetReader(
                    asset: asset,
                    duration: duration,
                    totalFrames: totalFrames,
                    progressHandler: progressHandler
                )
            } catch {
                // Safety net: preserve behavior on any reader failure.
                poseResults = try await extractPosesLegacy(
                    asset: asset,
                    duration: duration,
                    totalFrames: totalFrames,
                    progressHandler: progressHandler
                )
            }
        }

        guard !poseResults.isEmpty else {
            throw VideoProcessingError.noFramesExtracted
        }

        // Update to analyzing step for final processing
        currentStep = .analyzingPoses

        // Step 5: Create MovementRecording
        currentStep = .complete
        progress = 1.0
        progressHandler?(1.0)

        return MovementRecording(
            movementType: movementType,
            technique: technique,
            fightStance: fightStance,
            videoURL: url,
            duration: duration,
            poseData: poseResults
        )
    }

    // MARK: - Fast Extraction (AVAssetReader)

    private func extractPosesUsingAssetReader(
        asset: AVAsset,
        duration: TimeInterval,
        totalFrames: Int,
        progressHandler: ((Double) -> Void)?
    ) async throws -> [PoseDetectionResult] {
        let videoTrack = try await asset.loadTracks(withMediaType: .video).first
        guard let videoTrack else {
            throw VideoProcessingError.noVideoTrack
        }

        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let orientation = VideoProcessingHelpers.visionOrientation(forPreferredTransform: preferredTransform)
        let aspectRatio = VideoProcessingHelpers.displayAspectRatio(
            naturalSize: try await videoTrack.load(.naturalSize),
            preferredTransform: preferredTransform
        ) ?? 1

        let progressUpdate: @Sendable (Int) async -> Void = { [weak self] sampleIndex in
            guard let self else { return }

            // Throttle UI updates to reduce MainActor contention.
            if sampleIndex % 2 != 0 && sampleIndex != max(0, totalFrames - 1) {
                return
            }

            let extractionProgress = totalFrames > 0
                ? Double(sampleIndex + 1) / Double(totalFrames)
                : 0
            let overallProgress = 0.2 + (extractionProgress * 0.75)

            await MainActor.run {
                self.progress = overallProgress
                progressHandler?(overallProgress)
            }
        }

        return try await Task.detached(priority: .userInitiated) {
            let reader = try VideoFrameReader(asset: asset, videoTrack: videoTrack)
            let extractor = PoseExtractor()

            var people: [[[PoseKeypoint]]] = []
            people.reserveCapacity(max(0, totalFrames))

            let start = CFAbsoluteTimeGetCurrent()
            var emptyFrameCount = 0

            try await reader.forEachUniformSample(durationSeconds: duration, targetFPS: Self.targetFPS) { sampleIndex, pixelBuffer in
                guard let pixelBuffer else {
                    emptyFrameCount += 1
                    people.append([])
                    await progressUpdate(sampleIndex)
                    return
                }

                let downscaled = VideoProcessingHelpers.downscalePixelBuffer(
                    pixelBuffer,
                    maxWidth: 640,
                    maxHeight: 480
                ) ?? pixelBuffer

                let found = extractor.extractPeople(pixelBuffer: downscaled, orientation: orientation)
                if found.isEmpty {
                    emptyFrameCount += 1
                }

                people.append(found)
                await progressUpdate(sampleIndex)
            }

#if DEBUG
            if ProcessInfo.processInfo.environment["MOVEAI_POSE_DEBUG"] == "1" {
                let elapsed = CFAbsoluteTimeGetCurrent() - start
                let msPerFrame = totalFrames > 0 ? (elapsed * 1000.0) / Double(totalFrames) : 0
                print(
                    "🎬 VideoProcessor: AVAssetReader extraction finished in \(String(format: "%.2f", elapsed))s (\(String(format: "%.1f", msPerFrame))ms/frame), emptyFrames=\(emptyFrameCount)/\(totalFrames)"
                )
            }
#endif

            return Self.subjectPoses(people, aspectRatio: aspectRatio, duration: duration)
        }.value
    }

    /// Keeps only the person being filmed. One pose per frame, timed on the sampling grid.
    nonisolated private static func subjectPoses(
        _ people: [[[PoseKeypoint]]],
        aspectRatio: Double,
        duration: TimeInterval
    ) -> [PoseDetectionResult] {
        SubjectTracker.mainSubject(in: people, aspectRatio: aspectRatio, frameRate: targetFPS)
            .enumerated()
            .map { index, keypoints in
                let videoTime = min(Double(index) / targetFPS, duration)
                return PoseDetectionResult(
                    keypoints: keypoints,
                    frameIndex: index,
                    timestamp: Date(timeIntervalSince1970: videoTime)
                )
            }
    }

    // MARK: - Legacy Extraction (AVAssetImageGenerator)

    private func extractPosesLegacy(
        asset: AVAsset,
        duration: TimeInterval,
        totalFrames: Int,
        progressHandler: ((Double) -> Void)?
    ) async throws -> [PoseDetectionResult] {
        // Frames that can't be read are skipped, so keep each frame's own number.
        var peopleByFrame: [Int: [[PoseKeypoint]]] = [:]
        let extractor = PoseExtractor()

        try await VideoProcessingHelpers.extractFrames(
            from: asset,
            targetFPS: Self.targetFPS,
            frameHandler: { [weak self] pixelBuffer, frameIndex in
                guard let self = self else { return }

                let downscaledBuffer = VideoProcessingHelpers.downscalePixelBuffer(
                    pixelBuffer,
                    maxWidth: 640,
                    maxHeight: 480
                ) ?? pixelBuffer

                // The image generator has already turned the picture upright.
                let found = extractor.extractPeople(pixelBuffer: downscaledBuffer, orientation: .up)

                await MainActor.run {
                    peopleByFrame[frameIndex] = found

                    let extractionProgress = Double(frameIndex + 1) / Double(max(1, totalFrames))
                    let overallProgress = 0.2 + (extractionProgress * 0.75)
                    self.progress = overallProgress
                    progressHandler?(overallProgress)
                }
            },
            progressHandler: nil
        )

        guard let lastFrame = peopleByFrame.keys.max() else {
            return []
        }

        let aspectRatio = await VideoProcessingHelpers.displayAspectRatio(of: asset) ?? 1
        let people = (0...lastFrame).map { peopleByFrame[$0] ?? [] }
        return Self.subjectPoses(people, aspectRatio: aspectRatio, duration: duration)
            .filter { peopleByFrame[$0.frameIndex] != nil }
    }

    // MARK: - Cancellation

    func cancel() {
        isProcessing = false
        currentStep = .idle
        progress = 0.0
        poseAnalysisService.reset()
    }
}

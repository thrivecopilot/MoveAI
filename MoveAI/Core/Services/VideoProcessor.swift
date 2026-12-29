//
//  VideoProcessor.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
import AVFoundation

/// Service for processing uploaded videos to extract pose data
@MainActor
class VideoProcessor: ObservableObject {
    @Published var isProcessing = false
    @Published var progress: Double = 0.0
    @Published var currentStep: ProcessingStep = .idle

    enum ProcessingStep {
        case idle
        case validating
        case extractingFrames
        case analyzingPoses
        case complete
    }

    // MARK: - Main Processing Method

    /// Process a video file and extract pose data
    /// - Parameters:
    ///   - url: URL of the video file
    ///   - movementType: Type of movement being analyzed
    ///   - progressHandler: Optional callback for progress updates
    /// - Returns: MovementRecording with pose data
    ///
    /// Stops with a `CancellationError` when the calling task is cancelled.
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

        // Step 3 & 4: Extract and process frames in streaming mode (memory efficient)
        currentStep = .extractingFrames
        progress = 0.2
        progressHandler?(0.2)

        let poseResults = try await VideoPoseReader.poses(in: asset, duration: duration) { [weak self] fraction in
            await self?.report(0.2 + fraction * 0.75, to: progressHandler)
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

    private func report(_ value: Double, to progressHandler: ((Double) -> Void)?) {
        progress = value
        progressHandler?(value)
    }
}

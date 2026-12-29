import AVFoundation
import CoreVideo
import Foundation
import Vision

/// Reads the filmed person's pose from every frame of a video.
///
/// The one place where poses for a score come from: imported videos, recordings and the
/// command line tool all use it.
public enum VideoPoseReader {
    private static let sampleRate = PoseTrack.importedSampleRate

    /// One pose per point of an even 30 per second grid.
    /// - Parameter progress: Called with 0...1 while reading.
    public static func poses(
        in asset: AVAsset,
        duration: TimeInterval,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [PoseDetectionResult] {
        if ProcessInfo.processInfo.environment["MOVEAI_USE_LEGACY_FRAME_EXTRACTION"] == "1" {
            return try await readWithImageGenerator(asset, duration: duration, progress: progress)
        }
        do {
            return try await readWithAssetReader(asset, duration: duration, progress: progress)
        } catch {
            // The slower way opens some files that the asset reader cannot.
            try Task.checkCancellation()
            return try await readWithImageGenerator(asset, duration: duration, progress: progress)
        }
    }

    private static func readWithAssetReader(
        _ asset: AVAsset,
        duration: TimeInterval,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [PoseDetectionResult] {
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw VideoProcessingError.noVideoTrack
        }
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let orientation = VideoProcessingHelpers.visionOrientation(forPreferredTransform: preferredTransform)
        let aspectRatio = VideoProcessingHelpers.displayAspectRatio(
            naturalSize: try await videoTrack.load(.naturalSize),
            preferredTransform: preferredTransform
        ) ?? 1

        let reader = try VideoFrameReader(asset: asset, videoTrack: videoTrack)
        let extractor = PoseExtractor()
        let total = max(1, Int(duration * sampleRate))
        var people: [[[PoseKeypoint]]] = []
        people.reserveCapacity(total)

        try await reader.forEachUniformSample(durationSeconds: duration, targetFPS: sampleRate) { index, pixelBuffer in
            try Task.checkCancellation()
            people.append(pixelBuffer.map { find(in: $0, orientation: orientation, with: extractor) } ?? [])
            if index % 2 == 0 || index == total - 1 {
                await progress(Double(index + 1) / Double(total))
            }
        }
        return subjectPoses(people, aspectRatio: aspectRatio, duration: duration)
    }

    private static func readWithImageGenerator(
        _ asset: AVAsset,
        duration: TimeInterval,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [PoseDetectionResult] {
        let extractor = PoseExtractor()
        let total = max(1, Int(duration * sampleRate))
        // Frames that can't be read are skipped, so keep each frame's own number.
        var peopleByFrame: [Int: [[PoseKeypoint]]] = [:]

        try await VideoProcessingHelpers.extractFrames(
            from: asset,
            targetFPS: sampleRate,
            frameHandler: { pixelBuffer, index in
                // The image generator has already turned the picture upright.
                peopleByFrame[index] = find(in: pixelBuffer, orientation: .up, with: extractor)
                await progress(Double(index + 1) / Double(total))
            },
            progressHandler: nil
        )

        guard let lastFrame = peopleByFrame.keys.max() else { return [] }
        let aspectRatio = await VideoProcessingHelpers.displayAspectRatio(of: asset) ?? 1
        let people = (0...lastFrame).map { peopleByFrame[$0] ?? [] }
        return subjectPoses(people, aspectRatio: aspectRatio, duration: duration)
            .filter { peopleByFrame[$0.frameIndex] != nil }
    }

    private static func find(
        in pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation,
        with extractor: PoseExtractor
    ) -> [[PoseKeypoint]] {
        let picture = VideoProcessingHelpers.downscalePixelBuffer(pixelBuffer, maxWidth: 640, maxHeight: 480)
        return extractor.extractPeople(pixelBuffer: picture ?? pixelBuffer, orientation: orientation)
    }

    /// Keeps only the person being filmed. One pose per frame, timed on the sampling grid.
    private static func subjectPoses(
        _ people: [[[PoseKeypoint]]],
        aspectRatio: Double,
        duration: TimeInterval
    ) -> [PoseDetectionResult] {
        SubjectTracker.mainSubject(in: people, aspectRatio: aspectRatio, frameRate: sampleRate)
            .enumerated()
            .map { index, keypoints in
                PoseDetectionResult(
                    keypoints: keypoints,
                    frameIndex: index,
                    timestamp: Date(timeIntervalSince1970: min(Double(index) / sampleRate, duration))
                )
            }
    }
}

import CoreVideo
import Foundation
import ImageIO
import Vision

/// Reusable Vision pose extractor for processing multiple frames efficiently.
///
/// - Note: This type is not thread-safe. Use from a single task/queue.
final class PoseExtractor {
    private let request: VNDetectHumanBodyPoseRequest
    private let fallbackRequest: VNDetectHumanBodyPoseRequest
    private var shouldUseFallbackRequest = false
    /// Pictures Vision couldn't look at, which is not the same as finding nobody in them.
    private(set) var failedPictures = 0

    private static let jointNames: [VNHumanBodyPoseObservation.JointName] = [
        .nose, .leftEye, .rightEye, .leftEar, .rightEar,
        .neck, .leftShoulder, .rightShoulder, .leftElbow, .rightElbow,
        .leftWrist, .rightWrist, .leftHip, .rightHip, .root,
        .leftKnee, .rightKnee, .leftAnkle, .rightAnkle
    ]

    init() {
        let primary = VNDetectHumanBodyPoseRequest()
        let fallback = VNDetectHumanBodyPoseRequest()

        let supportedRevisions = type(of: primary).supportedRevisions.sorted()
        if let maxRevision = supportedRevisions.last {
            // Prefer the latest revision for parity with production analysis quality.
            primary.revision = maxRevision
        }
        if let minRevision = supportedRevisions.first, minRevision != primary.revision {
            // Keep a lower-revision fallback for runtimes where the latest model fails to load.
            fallback.revision = minRevision
        }

        self.request = primary
        self.fallbackRequest = fallback
    }

    /// Everyone Vision finds in the picture, in no particular order.
    /// `SubjectTracker` works out which of them is being filmed.
    func extractPeople(
        pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation
    ) -> [[PoseKeypoint]] {
        let handler = VNImageRequestHandler(
            cvPixelBuffer: pixelBuffer,
            orientation: orientation,
            options: [:]
        )

        if let people = people(shouldUseFallbackRequest ? fallbackRequest : request, with: handler) {
            return people
        }
        // If the primary revision fails due model-loading/runtime issues, permanently
        // fall back to the default revision for this extractor instance.
        if !shouldUseFallbackRequest {
            shouldUseFallbackRequest = true
            if let people = people(fallbackRequest, with: handler) { return people }
        }
        failedPictures += 1
        return []
    }

    /// nil when the request failed.
    private func people(
        _ poseRequest: VNDetectHumanBodyPoseRequest,
        with handler: VNImageRequestHandler
    ) -> [[PoseKeypoint]]? {
        do {
            try handler.perform([poseRequest])
            return (poseRequest.results ?? []).map(Self.keypoints(from:))
        } catch {
            return nil
        }
    }

    static func keypoints(from observation: VNHumanBodyPoseObservation) -> [PoseKeypoint] {
        jointNames.compactMap { jointName in
            guard let point = try? observation.recognizedPoint(jointName), point.confidence > 0.1 else {
                return nil
            }
            return PoseKeypoint(
                name: PoseAnalysisHelpers.jointNameToString(jointName),
                position: CGPoint(x: point.location.x, y: point.location.y),
                confidence: point.confidence
            )
        }
    }
}

import Foundation
import Vision
import CoreVideo

/// Follows the person being filmed while the camera is on. A guide only: scores come from the saved video.
@MainActor
class PoseAnalysisService: ObservableObject {
    @Published var isAnalyzing = false
    @Published var currentPose: PoseDetectionResult?
    
    private let visionQueue = DispatchQueue(label: "pose.analysis.queue", qos: .userInitiated)
    private var frameCount = 0

    /// Only used on `visionQueue`.
    private final class SubjectState: @unchecked Sendable {
        let extractor = PoseExtractor()
        var tracker = LiveSubjectTracker()
    }
    private let subject = SubjectState()
    
    // MARK: - Pose Detection
    
    /// The camera delivers its picture lying on its side. Vision finds far more of the body when it
    /// is told so, and the points then come back upright, like those of an imported video.
    nonisolated static let cameraOrientation: CGImagePropertyOrientation = .right

    func analyzeFrame(_ pixelBuffer: CVPixelBuffer) {
        guard !isAnalyzing else { return }
        
        isAnalyzing = true
        frameCount += 1
        let currentFrameCount = frameCount
        let time = ProcessInfo.processInfo.systemUptime
        let subject = subject
        
        visionQueue.async { [weak self] in
            let people = subject.extractor.extractPeople(pixelBuffer: pixelBuffer, orientation: Self.cameraOrientation)
            let aspectRatio = Double(CVPixelBufferGetHeight(pixelBuffer)) / Double(CVPixelBufferGetWidth(pixelBuffer))
            let index = subject.tracker.pick(from: people, aspectRatio: aspectRatio, at: time)
            let keypoints = index.map { people[$0] } ?? []
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isAnalyzing = false
                self.currentPose = PoseDetectionResult(keypoints: keypoints, frameIndex: currentFrameCount)
            }
        }
    }

    // MARK: - Reset
    
    func reset() {
        currentPose = nil
        frameCount = 0
        visionQueue.async { [subject] in
            subject.tracker = LiveSubjectTracker()
        }
    }
}

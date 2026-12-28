import QuartzCore
import SwiftUI

/// The time of the video frame on screen, read on each display refresh during playback.
///
/// It publishes only when the video frame changes, so a 30 fps video redraws the
/// skeleton 30 times a second and nothing else on the review screen.
@MainActor
final class PoseOverlayClock: ObservableObject {
    @Published private(set) var time: Double = 0

    /// Returns the start of the video frame on screen the given number of seconds from now.
    var readTime: @MainActor (_ lead: TimeInterval) -> Double = { _ in 0 }

    var isRunning = false {
        didSet {
            guard isRunning != oldValue else { return }
            if isRunning {
                start()
            } else {
                link?.invalidate()
                link = nil
            }
        }
    }

    private var link: CADisplayLink?

    /// Reads the time once, for example after a seek while paused.
    /// - Parameter lead: How long until the redraw reaches the screen.
    func refresh(lead: TimeInterval = 0) {
        let newTime = readTime(lead)
        if newTime != time {
            time = newTime
        }
    }

    private func start() {
        let target = DisplayLinkTarget(clock: self)
        let link = CADisplayLink(target: target, selector: #selector(DisplayLinkTarget.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }
}

/// CADisplayLink keeps its target alive, so it must not hold the clock itself.
@MainActor
private final class DisplayLinkTarget: NSObject {
    private weak var clock: PoseOverlayClock?

    init(clock: PoseOverlayClock) {
        self.clock = clock
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let clock else {
            link.invalidate()
            return
        }
        // What is drawn now appears at the next refresh, so draw the pose for that moment.
        clock.refresh(lead: max(0, link.targetTimestamp - CACurrentMediaTime()))
    }
}

/// The skeleton over a playing, paused or scrubbed video.
struct SyncedPoseOverlayView: View {
    let playback: PlaybackController
    @ObservedObject var clock: PoseOverlayClock
    let poses: [PoseDetectionResult]
    let previewSize: CGSize
    let isRecordedLive: Bool
    let highlightedJoints: [BodyJoint: FeedbackSeverity]

    @State private var track: PoseTrack?

    /// Cheap stand-in for comparing every pose on each update.
    private struct TrackKey: Equatable {
        let count: Int
        let firstTimestamp: Date?
        let lastTimestamp: Date?
        let duration: Double
        let frameCount: Int
    }

    private var trackKey: TrackKey {
        TrackKey(
            count: poses.count,
            firstTimestamp: poses.first?.timestamp,
            lastTimestamp: poses.last?.timestamp,
            // Only recordings are timed from the end of the video.
            duration: isRecordedLive ? playback.duration : 0,
            // Only imported videos are timed from the frames.
            frameCount: isRecordedLive ? 0 : playback.frameTimes.starts.count
        )
    }

    var body: some View {
        PoseOverlayView(
            // An empty pose draws nothing. A nil pose would show the camera's "Position yourself" hint.
            pose: track?.pose(at: clock.time) ?? PoseDetectionResult(keypoints: [], frameIndex: 0),
            previewSize: previewSize,
            flipXAxis: true,
            isUploadedVideo: !isRecordedLive,
            style: .telemetry,
            highlightedJoints: highlightedJoints
        )
        .task(id: trackKey) {
            track = PoseTrack(
                poses: poses,
                isRecordedLive: isRecordedLive,
                duration: playback.duration,
                frameTimes: playback.frameTimes
            )
        }
    }
}

#Preview {
    let playback = PlaybackController(videoURL: URL(fileURLWithPath: "/path/to/video.mp4"))
    SyncedPoseOverlayView(
        playback: playback,
        clock: playback.overlayClock,
        poses: [
            PoseDetectionResult(
                keypoints: [
                    PoseKeypoint(name: "leftShoulder", position: CGPoint(x: 0.4, y: 0.7), confidence: 0.9),
                    PoseKeypoint(name: "leftHip", position: CGPoint(x: 0.45, y: 0.5), confidence: 0.9)
                ],
                frameIndex: 0
            )
        ],
        previewSize: CGSize(width: 390, height: 693),
        isRecordedLive: false,
        highlightedJoints: [:]
    )
    .background(Color.black)
}

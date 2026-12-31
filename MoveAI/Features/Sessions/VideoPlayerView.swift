//
//  VideoPlayerView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI
import AVKit
import AVFoundation

/// The video with the body drawn on it, filling whatever space it is given.
struct VideoPlayerView: View {
    let poseData: [PoseDetectionResult]
    /// True for camera recordings, false for imported videos.
    let isRecordedLive: Bool
    @ObservedObject var playback: PlaybackController
    var showsFigure = true
    /// Shows the whole picture instead of filling the space.
    var showsWholePicture = false
    var nearSide: BodySide?
    /// What to mark at the moment on screen.
    var mark: FaultMark?

    var body: some View {
        GeometryReader { geometry in
            let picture = pictureSize(in: geometry.size)
            ZStack {
                Color.black
                if let player = playback.player, playback.playerStatus != .failed {
                    PlayerContainerView(player: player, useAspectFit: showsWholePicture)
                    if showsFigure, !poseData.isEmpty {
                        SyncedPoseOverlayView(
                            playback: playback,
                            clock: playback.overlayClock,
                            poses: poseData,
                            previewSize: picture,
                            isRecordedLive: isRecordedLive,
                            nearSide: nearSide,
                            mark: mark
                        )
                        .frame(width: picture.width, height: picture.height)
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                    }
                } else if playback.playerStatus == .failed {
                    // Near the top and clear of the side buttons, so large text doesn't reach the words below, even on a small iPhone.
                    Text("This video won't play")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.white)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .padding(.horizontal, 76)
                        .padding(.top, geometry.size.height * 0.15)
                        .frame(maxHeight: .infinity, alignment: .top)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .onAppear { playback.setup() }
    }

    private func pictureSize(in container: CGSize) -> CGSize {
        let video = playback.videoDisplaySize ?? CGSize(width: 9, height: 16)
        return showsWholePicture
            ? VideoSurfaceLayoutCalculator.fittedSize(containerSize: container, displaySize: video)
            : VideoSurfaceLayoutCalculator.filledSize(containerSize: container, displaySize: video)
    }
}

// MARK: - AVPlayer Container (controls disabled)
private struct PlayerContainerView: UIViewControllerRepresentable {
    let player: AVPlayer
    /// When true (e.g. review full-bleed), use aspect fit so entire frame is visible; otherwise aspect fill.
    var useAspectFit: Bool = false
    
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = false
        controller.videoGravity = VideoSurfaceLayoutCalculator.videoGravity(useAspectFit: useAspectFit)
        return controller
    }
    
    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
        uiViewController.showsPlaybackControls = false
        uiViewController.videoGravity = VideoSurfaceLayoutCalculator.videoGravity(useAspectFit: useAspectFit)
    }
}

enum VideoSurfaceLayoutCalculator {
    static func filledSize(containerSize: CGSize, displaySize: CGSize) -> CGSize {
        let safeContainerWidth = max(containerSize.width, 1)
        let safeContainerHeight = max(containerSize.height, 1)
        let safeDisplayWidth = max(displaySize.width, 1)
        let safeDisplayHeight = max(displaySize.height, 1)
        let fillScale = max(safeContainerWidth / safeDisplayWidth, safeContainerHeight / safeDisplayHeight)

        return CGSize(
            width: safeDisplayWidth * fillScale,
            height: safeDisplayHeight * fillScale
        )
    }

    static func fittedSize(containerSize: CGSize, displaySize: CGSize) -> CGSize {
        let width = max(displaySize.width, 1)
        let height = max(displaySize.height, 1)
        let scale = min(max(containerSize.width, 1) / width, max(containerSize.height, 1) / height)
        return CGSize(width: width * scale, height: height * scale)
    }

    static func videoGravity(useAspectFit: Bool) -> AVLayerVideoGravity {
        useAspectFit ? .resizeAspect : .resizeAspectFill
    }
}

// MARK: - Shared Playback Controller
@MainActor
final class PlaybackController: ObservableObject {
    enum SeekPrecision {
        case interactive
        case exact

        var tolerance: CMTime {
            switch self {
            case .interactive:
                return CMTime(seconds: 1.0 / 20.0, preferredTimescale: 600)
            case .exact:
                return .zero
            }
        }
    }

    @Published var player: AVPlayer?
    @Published var isPlaying = false {
        didSet { overlayClock.isRunning = isPlaying }
    }
    /// Playback position for the timeline and cues. Updated 10 times a second during
    /// playback because the whole review screen observes it. The skeleton uses `overlayClock`.
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var playerStatus: AVPlayerItem.Status = .unknown
    @Published var nominalFrameRate: Double = 30.0
    @Published private(set) var frameTimes = VideoFrameTimes()
    /// Display size of the video (naturalSize with preferredTransform applied). Used for aspect-fit layout; nil until loaded.
    @Published var videoDisplaySize: CGSize?

    /// Drives the skeleton. Only the overlay observes it.
    let overlayClock = PoseOverlayClock()
    @Published private(set) var playbackRate: Float = 1
    /// Start again from the beginning when the video ends.
    var loops = false
    /// Start by itself as soon as the video is ready.
    var playsWhenReady = false
    /// Where a slow-motion replay stops, and the speed to go back to afterwards.
    private var replay: (end: Double, rateAfter: Float)?

    private let videoURL: URL
    private let statusObserver = PlayerStatusObserver()
    private var didSetup = false
    private var seekQueue = SeekQueue()
    /// A seek asked for before the player was ready. Only the newest one matters.
    private var seekWhenReady: SeekQueue.Request?
    /// Position of the frame on screen while a seek is in flight.
    private var timeShownDuringSeek: Double = 0
    private var timeObserverToken: Any?
    private var endOfPlaybackObserver: NSObjectProtocol?
    /// Plain (non-@Published) reference so deinit can detach the time observer;
    /// @Published accessors are main-actor-isolated and unavailable in deinit.
    private var observedPlayer: AVPlayer?

    init(videoURL: URL) {
        self.videoURL = videoURL
        overlayClock.readTime = { [weak self] lead in self?.displayedFrameTime(lead: lead) ?? 0 }
    }

    deinit {
        if let timeObserverToken, let observedPlayer {
            observedPlayer.removeTimeObserver(timeObserverToken)
        }
        if let endOfPlaybackObserver {
            NotificationCenter.default.removeObserver(endOfPlaybackObserver)
        }
    }

    func setup() {
        guard !didSetup else { return }
        didSetup = true

        let player = AVPlayer(url: videoURL)
        player.defaultRate = playbackRate
        self.player = player
        self.observedPlayer = player

        if let playerItem = player.currentItem {
            statusObserver.observePlayerItem(playerItem)
            statusObserver.onStatusChange = { [weak self] status in
                self?.playerStatusChanged(to: status)
            }
        }

        // Drives playback-position UI. Fires only while the player's time
        // advances — unlike a free-running Timer, it costs nothing while paused.
        timeObserverToken = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let seconds = CMTimeGetSeconds(time)
                if seconds.isFinite, self.isPlaying, !self.seekQueue.isSeeking {
                    self.currentTime = seconds
                    if let replay = self.replay, seconds >= replay.end {
                        self.holdReplay(at: replay.end)
                    }
                }
            }
        }
        
        Task {
            if let duration = try? await player.currentItem?.asset.load(.duration) {
                self.duration = CMTimeGetSeconds(duration)
            }
            
            if let asset = player.currentItem?.asset {
                let tracks = try? await asset.loadTracks(withMediaType: .video)
                if let videoTrack = tracks?.first {
                    let size = try? await videoTrack.load(.naturalSize)
                    let frameRate = try? await videoTrack.load(.nominalFrameRate)
                    let preferredTransform = try? await videoTrack.load(.preferredTransform)
                    // #region agent log
                    let logData: [String: Any] = [
                        "hypothesisId": "H2,H3",
                        "naturalSize": size != nil ? "\(size!.width)x\(size!.height)" : "nil",
                        "preferredTransform": preferredTransform != nil ? "\(preferredTransform!)" : "nil",
                        "frameRate": frameRate != nil ? Double(frameRate!) : 0
                    ]
                    VideoProcessingHelpers.writeDebugLog("Video player track info", data: logData, location: "VideoPlayerView.swift:PlaybackController")
                    // #endregion
                    if let frameRate, frameRate > 0 {
                        await MainActor.run {
                            self.nominalFrameRate = Double(frameRate)
                            self.frameTimes.averageFrameRate = Double(frameRate)
                        }
                    }
                    // Display size for aspect-fit layout (orientation from preferredTransform).
                    if let naturalSize = size, let transform = preferredTransform {
                        let transformed = naturalSize.applying(transform)
                        let displaySize = CGSize(width: abs(transformed.width), height: abs(transformed.height))
                        await MainActor.run {
                            self.videoDisplaySize = displaySize
                        }
                    }
                    let starts = await Task.detached(priority: .userInitiated) {
                        try? VideoFrameReader.frameStartTimes(asset: asset, videoTrack: videoTrack)
                    }.value
                    if let starts, !starts.isEmpty {
                        self.frameTimes.starts = starts
                        self.overlayClock.refresh()
                    }
                }
            }
        }
        
        endOfPlaybackObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reachedEndOfVideo()
            }
        }
    }
    
    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard let player, playerStatus == .readyToPlay, !isPlaying else { return }
        // A player that sits at the very end does not move, so start over.
        if !seekQueue.isSeeking, duration > 0, seconds(of: player) >= duration - 0.001 {
            performSeek(to: 0)
        }
        player.play()
        isPlaying = true
        overlayClock.refresh()
    }

    /// Also ends a slow-motion replay and brings back the speed from before it.
    func pause() {
        endReplay()
        playsWhenReady = false
        guard let player, isPlaying else { return }
        player.pause()
        if !seekQueue.isSeeking {
            currentTime = seconds(of: player)
        }
        isPlaying = false
        overlayClock.refresh()
    }

    /// Plays one part of the video at the given speed and holds on its last frame.
    func playReplay(from start: Double, to end: Double, rate: Float) {
        guard playerStatus == .readyToPlay, end > start else { return }
        let rateAfter = replay?.rateAfter ?? playbackRate
        performSeek(to: start)
        setPlaybackRate(rate)
        replay = (end, rateAfter)
        play()
    }

    private func holdReplay(at end: Double) {
        pause()
        performSeek(to: frameTimes.holdTime(for: end, duration: duration))
    }

    private func reachedEndOfVideo() {
        // Already paused, for example by a replay that ended just before the video did.
        guard isPlaying else { return }
        if seekQueue.isSeeking {
            // The video ended just as a seek started, so play on from the new place.
            player?.play()
        } else if let replay {
            // The replay was meant to stop later than the video lasts.
            holdReplay(at: replay.end)
        } else if loops {
            performSeek(to: 0)
            player?.play()
        } else {
            pause()
            performSeek(to: 0)
        }
    }

    private func endReplay() {
        guard let finished = replay else { return }
        replay = nil
        setPlaybackRate(finished.rateAfter)
    }

    /// Sets the speed used by the current and later playback, for example 0.25.
    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        player?.defaultRate = rate
        if isPlaying {
            player?.rate = rate
        }
    }

    func performSeek(to time: Double, precision: SeekPrecision = .exact) {
        guard player != nil else { return }

        let upperBound = duration.isFinite && duration > 0 ? duration : max(time, 0)
        let request = SeekQueue.Request(
            time: max(0, min(time, upperBound)),
            isExact: precision == .exact
        )
        // Move the timeline with the finger. The video follows as each seek ends.
        currentTime = request.time

        guard playerStatus == .readyToPlay else {
            seekWhenReady = request
            return
        }
        enqueueSeek(request)
    }

    private func enqueueSeek(_ request: SeekQueue.Request) {
        guard let player else { return }
        if !seekQueue.isSeeking {
            timeShownDuringSeek = seconds(of: player)
        }
        if let next = seekQueue.request(request) {
            startSeek(next)
        }
    }

    private func startSeek(_ request: SeekQueue.Request) {
        guard let player else { return }
        let precision: SeekPrecision = request.isExact ? .exact : .interactive

        player.seek(
            to: CMTime(seconds: request.time, preferredTimescale: 600),
            toleranceBefore: precision.tolerance,
            toleranceAfter: precision.tolerance
        ) { [weak self] _ in
            Task { @MainActor in
                self?.seekEnded()
            }
        }
    }

    private func seekEnded() {
        guard let player else { return }
        timeShownDuringSeek = seconds(of: player)
        if let next = seekQueue.finish() {
            startSeek(next)
        } else {
            currentTime = timeShownDuringSeek
        }
        overlayClock.refresh()
    }

    private func playerStatusChanged(to status: AVPlayerItem.Status) {
        playerStatus = status
        switch status {
        case .readyToPlay:
            if let request = seekWhenReady {
                seekWhenReady = nil
                enqueueSeek(request)
            }
            if playsWhenReady {
                playsWhenReady = false
                play()
            }
        case .failed:
            // A failed item may never report the end of a seek.
            seekQueue = SeekQueue()
            seekWhenReady = nil
        default:
            break
        }
    }

    /// Start time of the video frame that is on screen `lead` seconds from now.
    private func displayedFrameTime(lead: TimeInterval) -> Double {
        guard let player else { return 0 }
        let time: Double
        if seekQueue.isSeeking {
            time = timeShownDuringSeek
        } else {
            // The timebase rate is 0 while paused or waiting for data, unlike `player.rate`.
            let rate = player.currentItem?.timebase.map { CMTimebaseGetRate($0) } ?? 0
            time = seconds(of: player) + lead * rate
        }
        return frameTimes.frameStart(at: time)
    }

    private func seconds(of player: AVPlayer) -> Double {
        let time = CMTimeGetSeconds(player.currentTime())
        return time.isFinite ? time : 0
    }
    
    func timeString(_ time: Double) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Player Status Observer
class PlayerStatusObserver: NSObject, ObservableObject {
    @Published var status: AVPlayerItem.Status = .unknown
    var onStatusChange: ((AVPlayerItem.Status) -> Void)?

    // Block-based observation invalidates itself when this object (or the
    // token) deallocates — old-style addObserver had no matching removeObserver
    // and could crash when the player item outlived this observer.
    private var statusObservation: NSKeyValueObservation?

    func observePlayerItem(_ playerItem: AVPlayerItem) {
        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] playerItem, _ in
            DispatchQueue.main.async {
                self?.status = playerItem.status
                self?.onStatusChange?(playerItem.status)
                if playerItem.status == .failed {
                    Log.video.error("VideoPlayerView player failed to load: \(playerItem.error?.localizedDescription ?? "Unknown error", privacy: .public)")
                }
            }
        }
    }
}


#Preview {
    VideoPlayerView(
        poseData: [],
        isRecordedLive: false,
        playback: PlaybackController(videoURL: URL(fileURLWithPath: "/path/to/video.mp4"))
    )
}

//
//  VideoReviewLayoutView.swift
//  MoveAI
//
//  Full-screen video with one fault and one cue. Swipe up for details.
//  Requirements: docs/screens/video-review.md
//

import AVFoundation
import SwiftUI

/// How far the details are pulled up over the video.
enum ReviewDetailsHeight {
    case half, full

    var detent: PresentationDetent { self == .half ? .medium : .large }
}

struct VideoReviewLayoutView: View {
    let session: Session
    @ObservedObject var sessionManager: SessionManager
    let onExit: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var tabBarVisibility: TabBarVisibility

    @StateObject private var playback: PlaybackController
    @ObservedObject private var clipReader = ClipReader.shared

    // What is drawn over the video
    @State private var poses: [PoseDetectionResult] = []
    @State private var nearSide: BodySide?
    @State private var wave: [Double] = []
    @State private var timeline = ReviewTimeline(result: nil, firstPose: nil, offset: 0)
    @State private var showsFigure = true
    @State private var showsWholePicture = false

    // The fault on screen
    @State private var faults: [FormFault] = []
    @State private var selectedFaultId: String?

    // Details
    @State private var showingDetails: Bool
    @State private var detailsDetent: PresentationDetent
    private let opensNotes: Bool
    @State private var leavesAfterDetails = false
    @State private var momentToWatch: FormFeedback?

    // Analysis
    @State private var isAnalyzing = false
    @State private var failedChange: ClipReader.Selection?
    @State private var failedToReadPoses = false
    @State private var hasConfirmedEmptyPoses = false
    @State private var analysisErrorMessage: String?
    @State private var showingTechniquePicker = false

    // Sharing and deleting
    @State private var sharePayload: SharePayload?
    @State private var isExportingHighlight = false
    @State private var highlightExportError: String?
    @State private var highlightExportTask: Task<Void, Never>?
    @State private var showingDeleteConfirmation = false

    private let analysisService: AnalysisServiceProtocol = PoseBasedAnalysisService()
    private static let speeds: [Float] = [1, 0.5, 0.25]

    init(
        session: Session,
        sessionManager: SessionManager,
        onExit: (() -> Void)? = nil,
        initialDetails: ReviewDetailsHeight? = nil,
        opensNotes: Bool = false
    ) {
        self.session = session
        self.sessionManager = sessionManager
        self.onExit = onExit
        self.opensNotes = opensNotes
        _showingDetails = State(initialValue: initialDetails != nil)
        _detailsDetent = State(initialValue: (initialDetails ?? .half).detent)
        _faults = State(initialValue: session.analysisResult.map { FormFault.all(in: $0) } ?? [])
        _playback = StateObject(wrappedValue: PlaybackController(videoURL: session.videoURL))
    }

    /// The saved copy, which changes when analysis or notes are saved.
    private var current: Session {
        sessionManager.sessions.first { $0.id == session.id } ?? session
    }

    private var fault: FormFault? {
        faults.first { $0.id == selectedFaultId } ?? faults.first
    }

    var body: some View {
        ZStack {
            video
            shade
            controls
        }
        .background(Color.black.ignoresSafeArea())
        // The video is dark whatever the phone is set to, so what sits on it is always in dark mode.
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .top) {
            if isExportingHighlight {
                highlightExportToast
                    .padding(.top, 64)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(CoachTheme.Motion.quick, value: isExportingHighlight)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.VideoReview.root)
        .storageErrorNotice(sessionManager, isVisible: !showingDetails && !showingTechniquePicker && sharePayload == nil)
        .sheet(isPresented: $showingDetails, onDismiss: detailsDismissed) { details }
        .background { otherSheets }
        .onAppear {
            tabBarVisibility.isHidden = true
            playback.loops = true
            playback.playsWhenReady = !showingDetails
                && UIAccessibility.isVideoAutoplayEnabled
                && !UIAccessibility.isReduceMotionEnabled
        }
        .onDisappear {
            playback.pause()
            highlightExportTask?.cancel()
            highlightExportTask = nil
            tabBarVisibility.isHidden = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { playback.pause() }
        }
        .onChange(of: current.analysisResult?.timestamp, initial: true) { _, _ in
            faults = current.analysisResult.map { FormFault.all(in: $0) } ?? []
        }
        .task(id: session.id) {
            // Leaving the screen doesn't discard an in-flight read or score.
            await Task { await prepareReview() }.value
        }
        .task(id: DrawingKey(duration: playback.duration, poseCount: poses.count, isRecordedLive: current.isRecordedLive, analyzed: current.analysisResult?.timestamp)) {
            await prepareDrawing()
        }
    }

    /// Share, delete and technique screens. Kept apart because a view shows one sheet at a time.
    private var otherSheets: some View {
        Color.clear
            .sheet(isPresented: $showingTechniquePicker) {
                MuayThaiTechniqueSelectionView { technique, stance in
                    showingTechniquePicker = false
                    applyTechniqueChange(technique: technique, stance: stance)
                }
                .storageErrorNotice(sessionManager)
            }
            .sheet(item: $sharePayload) { payload in
                ActivityShareSheet(payload: payload)
                    .presentationDetents([.medium, .large])
            }
            .alert(
                "Couldn't make the highlight clip",
                isPresented: Binding(
                    get: { highlightExportError != nil },
                    set: { if !$0 { highlightExportError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(highlightExportError ?? "Please try again.")
            }
            .confirmationDialog(
                "Delete this session?",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Session", role: .destructive) {
                    if sessionManager.deleteSession(current) { leave() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes the recorded video and analysis from this device.")
            }
    }

    // MARK: - Video

    private var video: some View {
        GeometryReader { geometry in
            VideoPlayerView(
                poseData: poses,
                isRecordedLive: current.isRecordedLive,
                playback: playback,
                showsFigure: showsFigure,
                showsWholePicture: showsWholePicture,
                nearSide: nearSide,
                mark: mark
            )
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .onTapGesture {
                playback.togglePlayPause()
            }
            .gesture(
                DragGesture(minimumDistance: 30).onEnded { value in
                    if value.translation.height < -60 { openDetails() }
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your clip")
            .accessibilityIdentifier(AccessibilityID.VideoReview.videoSurface)
        }
        .ignoresSafeArea()
    }

    /// Marks the fault only while it is happening.
    private var mark: FaultMark? {
        guard let fault else { return nil }
        return fault.moments
            .first { abs(timeline.time(of: $0) - playback.currentTime) <= 0.35 }
            .map { FaultMark(moment: $0, nearSide: nearSide) }
    }

    private var shade: some View {
        GeometryReader { geometry in
            // The decorative gradients must not impose a minimum height on the
            // review. In landscape (or a short window), scale them together.
            let scale = min(1, geometry.size.height / 550)
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 150 * scale)
                Spacer(minLength: 0)
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.75), location: 0.5),
                        .init(color: .black.opacity(0.92), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 400 * scale)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Controls

    private var controls: some View {
        // Two layers, so that large text on a small phone can't push the top bar off the screen.
        ZStack {
            VStack(spacing: 0) {
                topBar
                sideButtons
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 14)
                    .padding(.top, 8)
            }
            .frame(maxHeight: .infinity, alignment: .top)

            // The details cover this part.
            if !showingDetails {
                VStack(alignment: .leading, spacing: 14) {
                    coaching
                    transport
                    detailsButton
                }
                .padding(.horizontal, 20)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        // Past this size the words would cover the body they are about. Details has no limit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: close) { roundIcon("xmark") }
                .accessibilityLabel("Close")
                .accessibilityIdentifier(AccessibilityID.VideoReview.closeButton)

            Text(current.displayName)
                .font(.headline)
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier(AccessibilityID.VideoReview.sessionTitle)

            // The share screen can't open while the details are open.
            if showingDetails {
                Color.clear.frame(width: 44, height: 44)
            } else {
                shareMenu
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        // Like a navigation bar, the title stops growing before it covers the video.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.VideoReview.topBar)
    }

    private var shareMenu: some View {
        let session = current
        let hasVideo = FileManager.default.fileExists(atPath: session.videoURL.path)
        return Menu {
            if hasVideo {
                Button {
                    exportAndShareHighlightVideo(for: session)
                } label: {
                    Label("Share Highlight Video", systemImage: "sparkles.tv")
                }
                .disabled(isExportingHighlight)
            }
            if session.score != nil {
                Button {
                    presentShareSheet(for: session, includeVideo: false)
                } label: {
                    Label("Share Score Card", systemImage: "square.and.arrow.up")
                }
            }
            if hasVideo {
                Button {
                    presentShareSheet(for: session, includeVideo: true)
                } label: {
                    Label(session.score != nil ? "Share Card & Raw Video" : "Share Raw Video", systemImage: "video.badge.plus")
                }
            }
            Divider()
            Button(role: .destructive) {
                showingDeleteConfirmation = true
            } label: {
                Label("Delete Session", systemImage: "trash")
            }
        } label: {
            roundIcon("square.and.arrow.up")
        }
        .accessibilityLabel("Share")
        .accessibilityIdentifier(AccessibilityID.VideoReview.shareButton)
    }

    private var sideButtons: some View {
        VStack(spacing: 12) {
            if let score = current.score {
                Button(action: openDetails) {
                    CoachScoreRing(score: score, isOnVideo: true)
                        .background(Circle().fill(.black.opacity(0.4)))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the details")
                .accessibilityIdentifier(AccessibilityID.VideoReview.score)
            } else if current.hasAnalysis {
                Button(action: openDetails) {
                    roundIcon("eye.slash")
                }
                .accessibilityLabel("No score")
                .accessibilityHint("Opens the details")
            }
            if !poses.isEmpty {
                Button { showsFigure.toggle() } label: {
                    roundIcon("figure.arms.open", isDimmed: !showsFigure)
                }
                .accessibilityLabel("Body lines")
                .accessibilityValue(showsFigure ? "On" : "Off")
            }
            Button { showsWholePicture.toggle() } label: {
                roundIcon(showsWholePicture
                    ? "arrow.up.left.and.arrow.down.right"
                    : "arrow.down.right.and.arrow.up.left")
            }
            .accessibilityLabel(showsWholePicture ? "Fill the screen" : "Show the whole picture")

            Button(action: nextSpeed) {
                Text(speedText)
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.black.opacity(0.4)))
            }
            .accessibilityLabel("Speed")
            .accessibilityValue(speedText)
        }
        .buttonStyle(.plain)
    }

    private func roundIcon(_ name: String, isDimmed: Bool = false) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .bold))
            .foregroundColor(.white.opacity(isDimmed ? 0.45 : 1))
            .frame(width: 44, height: 44)
            .background(Circle().fill(.black.opacity(0.4)))
            .contentShape(Circle())
    }

    private var speedText: String {
        switch playback.playbackRate {
        case 0.25: return "¼×"
        case 0.5: return "½×"
        default: return "1×"
        }
    }

    private func nextSpeed() {
        CoachHaptics.selection()
        let index = Self.speeds.firstIndex(of: playback.playbackRate) ?? 0
        playback.setPlaybackRate(Self.speeds[(index + 1) % Self.speeds.count])
    }

    // MARK: - The one fault and its cue

    private struct CoachingAction {
        let title: String
        let identifier: String
        let run: () -> Void
    }

    private struct Coaching {
        var label: String?
        var headline: String
        var detail: String
        var isQuote = false
        var isBusy = false
        var action: CoachingAction?
    }

    private var coachingContent: Coaching {
        if isAnalyzing, failedChange != nil {
            let retained = current.hasAnalysis ? " Your previous result is still saved." : ""
            if let percent = clipReader.percent[session.id] {
                return Coaching(headline: "Reassessing your form", detail: "\(percent)% done." + retained, isBusy: true)
            }
            return Coaching(headline: "Reassessing your form", detail: "This takes a few seconds." + retained, isBusy: true)
        }
        if hasConfirmedEmptyPoses {
            let retained = current.hasAnalysis ? " Your previous result is still saved." : ""
            return Coaching(headline: "No body in this clip", detail: "Film again with your whole body in frame." + retained)
        }
        if let message = analysisErrorMessage {
            let action = !failedToReadPoses && session.movementType == .muayThai
                ? CoachingAction(title: "Choose the strike", identifier: AccessibilityID.VideoReview.chooseTechnique) {
                    showingTechniquePicker = true
                }
                : CoachingAction(title: "Try again", identifier: AccessibilityID.VideoReview.tryAgain) {
                    Task { await prepareReview(changingTo: failedChange) }
                }
            return Coaching(headline: "Couldn't read this clip", detail: message, action: action)
        }
        if let result = current.analysisResult {
            let rep = timeline.rep(at: playback.currentTime)
            let label = rep.map { "Rep \($0.number) of \(timeline.reps.count)" }
            if let fault {
                return Coaching(label: label, headline: fault.lines.fault, detail: fault.lines.cue, isQuote: true)
            }
            if let checks = FormFault.checksSummary(in: result) {
                return Coaching(label: label, headline: checks.headline, detail: checks.detail)
            }
            if let problem = FormFault.clipProblem(in: result) {
                return Coaching(headline: problem.fault, detail: problem.cue)
            }
            return Coaching(label: label, headline: "That looked good", detail: "Nothing to fix in this clip.")
        }
        if let percent = clipReader.percent[session.id] {
            return Coaching(headline: "Following your movement", detail: "\(percent)% done", isBusy: true)
        }
        return Coaching(headline: "Watching your form", detail: "This takes a few seconds.", isBusy: true)
    }

    private var coaching: some View {
        let content = coachingContent
        return VStack(alignment: .leading, spacing: 6) {
            if let label = content.label {
                Text(label)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(0.8))
            }
            HStack(spacing: 12) {
                Text(content.headline)
                    .coachDisplay(42)
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(AccessibilityID.VideoReview.fault)
                if content.isBusy {
                    ProgressView().tint(.white)
                }
            }
            if !content.detail.isEmpty {
                Text(content.isQuote ? "“\(content.detail)”" : content.detail)
                    .font(.title3)
                    .foregroundColor(.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(AccessibilityID.VideoReview.cue)
            }
            if let action = content.action {
                Button(action.title, action: action.run)
                    .buttonStyle(CoachPrimaryButtonStyle())
                    .padding(.top, 8)
                    .accessibilityIdentifier(action.identifier)
            }
        }
        // Taps on the words reach the video behind them, except when there is a button.
        .allowsHitTesting(content.action != nil)
        .shadow(color: .black.opacity(0.35), radius: 6)
    }

    // MARK: - Playback

    private var transport: some View {
        HStack(spacing: 14) {
            Button { playback.togglePlayPause() } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.black)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(.white))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier(AccessibilityID.VideoReview.playPauseButton)

            ReviewTimelineView(
                playback: playback,
                currentTime: playback.currentTime,
                duration: playback.duration,
                wave: wave,
                faultTimes: fault?.moments.map { timeline.time(of: $0) } ?? [],
                onTapFault: { index in
                    guard let moments = fault?.moments, moments.indices.contains(index) else { return }
                    let span = timeline.span(around: moments[index])
                    playback.playReplay(from: span.start, to: span.end, rate: playback.playbackRate)
                }
            )
        }
    }

    private var detailsButton: some View {
        Button(action: openDetails) {
            Label("Details", systemImage: "chevron.up")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white.opacity(0.85))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityID.VideoReview.detailsButton)
    }

    // MARK: - Details

    private var details: some View {
        ReviewDetailsView(
            session: current,
            sessionManager: sessionManager,
            faults: faults,
            comparison: AthleteMemoryEngine.compareSession(current, against: sessionManager.sessions),
            opensNotes: opensNotes,
            openFault: fault?.id,
            onWatch: watch,
            onSaveNotes: saveNotes,
            onChangeTechnique: session.movementType == .muayThai && !isAnalyzing && !hasConfirmedEmptyPoses
                ? { technique, stance in
                    showingDetails = false
                    applyTechniqueChange(technique: technique, stance: stance)
                }
                : nil
        )
        .presentationDetents([.medium, .large], selection: $detailsDetent)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationDragIndicator(.visible)
        .presentationBackground(CoachTheme.Palette.background)
    }

    private func openDetails() {
        detailsDetent = .medium
        showingDetails = true
    }

    private func detailsDismissed() {
        if leavesAfterDetails {
            leave()
        } else if let moment = momentToWatch {
            momentToWatch = nil
            let time = timeline.time(of: moment)
            playback.playReplay(from: replayStart(of: moment), to: time, rate: 0.25)
        }
    }

    /// Closes the details, because they cover the legs. Once they are gone, plays into the fault in
    /// slow motion and holds there.
    private func watch(_ fault: FormFault, _ moment: FormFeedback) {
        selectedFaultId = fault.id
        momentToWatch = moment
        playback.pause()
        playback.performSeek(to: replayStart(of: moment))
        showingDetails = false
    }

    private func replayStart(of moment: FormFeedback) -> Double {
        max(0, timeline.time(of: moment) - 1.2)
    }

    private func close() {
        if showingDetails {
            // The details have to be gone before the screen under them can go.
            leavesAfterDetails = true
            showingDetails = false
        } else {
            leave()
        }
    }

    private func leave() {
        if let onExit {
            onExit()
        } else {
            dismiss()
        }
    }

    // MARK: - Drawing

    private struct DrawingKey: Equatable {
        let duration: Double
        let poseCount: Int
        let isRecordedLive: Bool
        let analyzed: Date?
    }

    private func prepareDrawing() async {
        let poses = poses
        let duration = playback.duration
        let isRecordedLive = current.isRecordedLive
        let movement = session.movementType
        guard !poses.isEmpty, duration > 0 else {
            timeline = ReviewTimeline(result: current.analysisResult, firstPose: poses.first?.timestamp, offset: 0)
            return
        }
        let videoURL = session.videoURL
        let prepared = await Task.detached(priority: .userInitiated) {
            () -> (offset: Double, wave: [Double], nearSide: BodySide?) in
            let track = PoseTrack(poses: poses, isRecordedLive: isRecordedLive, duration: duration)
            let aspectRatio = await VideoProcessingHelpers.displayAspectRatio(of: AVURLAsset(url: videoURL))
            return (
                track.sampleTimes.first ?? 0,
                ClipMotion.wave(track: track, movement: movement, isRecordedLive: isRecordedLive, duration: duration),
                BodySide.facingCamera(in: poses, isRecordedLive: isRecordedLive, aspectRatio: aspectRatio)
            )
        }.value
        guard !Task.isCancelled else { return }
        timeline = ReviewTimeline(
            result: current.analysisResult,
            firstPose: poses.first?.timestamp,
            offset: prepared.offset
        )
        wave = prepared.wave
        nearSide = prepared.nearSide
    }

    // MARK: - Sharing

    private func presentShareSheet(for session: Session, includeVideo: Bool) {
        CoachHaptics.impact(.light)
        playback.pause()
        sharePayload = SharePayload(
            items: SessionSharePayloadBuilder.activityItems(session: session, includeVideo: includeVideo)
        )
    }

    private func exportAndShareHighlightVideo(for session: Session) {
        guard !isExportingHighlight else { return }
        CoachHaptics.impact(.light)
        playback.pause()

        // The exported clip draws the body too, so it needs the poses.
        let hydrated = sessionManager.currentSession(for: session)
        isExportingHighlight = true
        highlightExportError = nil

        highlightExportTask = Task {
            defer {
                isExportingHighlight = false
                highlightExportTask = nil
            }
            do {
                let file = try await ShareVideoExporter.exportHighlightVideo(for: hydrated)
                guard !Task.isCancelled else { return }
                CoachHaptics.success()
                sharePayload = SharePayload(
                    items: SessionSharePayloadBuilder.highlightItems(session: hydrated, exportedURL: file.url),
                    highlight: file
                )
            } catch ShareVideoExportError.cancelled {
                // Leaving the screen cancels the export. Nothing to say.
            } catch {
                highlightExportError = error.localizedDescription
            }
        }
    }

    private var highlightExportToast: some View {
        HStack(spacing: 10) {
            ProgressView().tint(.white)
            Text("Making your highlight clip")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Capsule().fill(.black.opacity(0.85)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("VideoReview.HighlightExportToast")
    }

    // MARK: - Saving and analysis

    private func saveNotes(_ notes: String) {
        let saved = current
        sessionManager.updateSession(Session(
            id: saved.id, movementType: saved.movementType, technique: saved.technique,
            fightStance: saved.fightStance, videoURL: saved.videoURL, timestamp: saved.timestamp,
            analysisResult: saved.analysisResult, poseData: saved.poseData,
            notes: notes.isEmpty ? nil : notes, isRecordedLive: saved.isRecordedLive
        ))
    }

    private func applyTechniqueChange(technique: MuayThaiTechnique?, stance: FightStance?) {
        Task { await prepareReview(changingTo: .init(technique: technique, stance: stance)) }
    }

    private func prepareReview(changingTo change: ClipReader.Selection? = nil) async {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        defer { isAnalyzing = false }
        analysisErrorMessage = nil
        failedToReadPoses = true
        hasConfirmedEmptyPoses = false
        failedChange = change
        do {
            poses = try await clipReader.posesForReview(current, in: sessionManager)
            failedToReadPoses = false
            hasConfirmedEmptyPoses = poses.isEmpty
            // An empty completed read is saved by the reader. Retrying it or changing
            // the strike cannot help; keep any existing score and advise filming again.
            guard !hasConfirmedEmptyPoses else {
                failedChange = nil
                return
            }
            try await clipReader.scoreForReview(current, poses: poses, changingTo: change,
                                                in: sessionManager, using: analysisService)
            if change != nil { selectedFaultId = nil }
            failedChange = nil
        } catch is CancellationError {
            // The session was removed while the reader was working.
        } catch {
            // If opening an already-scored clip fails to restore the overlay (e.g. the
            // video itself was deleted), its saved coaching is still valid to display.
            if change != nil || !current.hasAnalysis {
                let retained = current.hasAnalysis ? " Your previous result is still saved." : ""
                analysisErrorMessage = error.localizedDescription + retained
            }
        }
    }
}

#if DEBUG
#Preview("Review") {
    VideoReviewLayoutView(session: PreviewData.sessionWithAnalysis(), sessionManager: SessionManager())
        .environmentObject(TabBarVisibility())
}

#Preview("Not analyzed") {
    VideoReviewLayoutView(session: PreviewData.sessionWithoutAnalysis(), sessionManager: SessionManager())
        .environmentObject(TabBarVisibility())
}
#endif

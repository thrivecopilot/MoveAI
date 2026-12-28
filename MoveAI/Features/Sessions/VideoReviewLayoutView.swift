//
//  VideoReviewLayoutView.swift
//  MoveAI
//
//  Video + timeline + tabs (Overview / Issues / Notes). Designed to be
//  presented in the native system sheet (same as first-results after upload)
//  so the sheet’s presentationDetents provide the draggable behavior.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI
import AVFoundation

enum SheetDetentLayoutCalculator {
    static func sheetHeight(
        for state: AnalysisSheetState,
        availableHeight: CGFloat,
        minCollapsedHeight: CGFloat
    ) -> CGFloat {
        let handleMinHeight = minCollapsedHeight > 0 ? minCollapsedHeight : DragHandleMetrics.minCollapsedHeight

        switch state {
        case .collapsed:
            return handleMinHeight
        case .medium:
            let minMedium: CGFloat = handleMinHeight + 104
            let maxMedium: CGFloat = handleMinHeight + 140
            let baseHeight = availableHeight * state.sheetFraction
            let mediumHeight = min(maxMedium, max(minMedium, baseHeight))
            return min(availableHeight * 0.9, mediumHeight)
        case .expanded:
            return availableHeight * state.sheetFraction
        }
    }
}

struct VideoReviewLayoutView: View {
    let session: Session
    @ObservedObject var sessionManager: SessionManager
    let onExit: (() -> Void)?
    @Environment(\.dismiss) var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var tabBarVisibility: TabBarVisibility
    
    @State private var selectedTab: AnalysisSheetTab = .overview
    @State private var sheetState: AnalysisSheetState = .medium
    @State private var dragOffset: CGFloat = 0
    @State private var seekToTime: TimeInterval?
    @State private var notes: String = ""
    @State private var isEditingNotes = false
    @State private var isAnalyzing = false
    @State private var analysisErrorMessage: String?
    @State private var showingTechniquePicker = false
    @State private var showingShareSheet = false
    @State private var shareItems: [Any] = []
    @State private var isExportingHighlight = false
    @State private var highlightExportError: String?
    @State private var highlightExportTask: Task<Void, Never>?
    @State private var showingDeleteConfirmation = false
    @State private var cueOverlay: CoachingCueOverlay?
    @State private var pausedCueTask: Task<Void, Never>?
    @State private var playbackBarHeight: CGFloat = 0
    @State private var minCollapsedHeight: CGFloat = DragHandleMetrics.minCollapsedHeight
    @State private var videoSurfaceFrame: CGRect = .zero
    @State private var sheetContainerFrame: CGRect = .zero
    @State private var playbackBarFrame: CGRect = .zero
    
    @StateObject private var playback: PlaybackController
    @StateObject private var reviewModel: SessionReviewViewModel
    
    private static let layoutCoordinateSpaceName = "VideoReview.LayoutSpace"
    private let backgroundColor = Color(red: 0.04, green: 0.05, blue: 0.07)
    private let analysisService: AnalysisServiceProtocol = PoseBasedAnalysisService()
    
    init(
        session: Session,
        sessionManager: SessionManager,
        onExit: (() -> Void)? = nil,
        initialSheetState: AnalysisSheetState = .medium,
        initialTab: AnalysisSheetTab = .overview
    ) {
        self.session = session
        self.sessionManager = sessionManager
        self.onExit = onExit
        _sheetState = State(initialValue: initialSheetState)
        _selectedTab = State(initialValue: initialTab)
        _playback = StateObject(wrappedValue: PlaybackController(videoURL: session.videoURL))
        _reviewModel = StateObject(wrappedValue: SessionReviewViewModel(analysisResult: session.analysisResult))
    }
    
    var body: some View {
        let currentSession = sessionManager.sessions.first(where: { $0.id == session.id }) ?? session
        return NavigationStack {
            GeometryReader { geometry in
                let totalHeight = geometry.size.height
                let topInset = geometry.safeAreaInsets.top
                let bottomInset = geometry.safeAreaInsets.bottom
                let probeValue = layoutProbeValue(
                    containerSize: geometry.size,
                    safeTop: topInset,
                    safeBottom: bottomInset
                )
                let topBarHeight: CGFloat = 54
                let estimatedBarHeight: CGFloat = 72
                let playbackHeight = max(playbackBarHeight, estimatedBarHeight)
                let availableSheetHeight = max(0, totalHeight - playbackHeight)
                let collapsedHeight = sheetHeight(for: .collapsed, availableHeight: availableSheetHeight)
                let mediumHeight = sheetHeight(for: .medium, availableHeight: availableSheetHeight)
                let expandedHeight = sheetHeight(for: .expanded, availableHeight: availableSheetHeight)
                let currentSheetHeight = sheetHeight(for: sheetState, availableHeight: availableSheetHeight)
                let maxUp = -(expandedHeight - currentSheetHeight)
                let maxDown = max(0, currentSheetHeight - collapsedHeight)
                let detentHeights: [AnalysisSheetState: CGFloat] = [
                    .collapsed: collapsedHeight,
                    .medium: mediumHeight,
                    .expanded: expandedHeight
                ]
                
                let effectiveSheetHeight = max(0, currentSheetHeight - dragOffset)
                
                ZStack(alignment: .bottom) {
                    backgroundColor
                        .ignoresSafeArea()
                    
                    // Video fills the band edge-to-edge horizontally (Photos-like).
                    // Explicit screen width: parent containers (nested NavigationStack /
                    // pushed destination) can propose a narrower width on device, and
                    // horizontal safe-area insets are zero in portrait, so
                    // .ignoresSafeArea(edges: .horizontal) cannot recover the gap.
                    // The player clips its own content, so no outer .clipped() is needed.
                    videoSection(constrainedHeight: totalHeight, cueTopPadding: topBarHeight + 12)
                        .frame(width: DeviceInfo.screenWidth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(
                                    key: VideoSurfaceFrameKey.self,
                                    value: proxy.frame(in: .named(Self.layoutCoordinateSpaceName))
                                )
                            }
                        )
                    
                    VStack(spacing: 0) {
                        analysisSheet(
                            maxUp: maxUp,
                            maxDown: maxDown,
                            currentHeight: currentSheetHeight,
                            detentHeights: detentHeights,
                            sessionForContent: currentSession
                        )
                            .frame(height: effectiveSheetHeight)
                            .frame(maxWidth: .infinity)
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: SheetContainerFrameKey.self,
                                        value: proxy.frame(in: .global)
                                    )
                                }
                            )
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier(AccessibilityID.VideoReview.sheet)
                    }
                    .frame(maxWidth: .infinity)
                }
                .coordinateSpace(name: Self.layoutCoordinateSpaceName)
                .overlay(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.001))
                        .frame(width: 2, height: 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("VideoReview.LayoutProbe")
                        .accessibilityLabel("Video Review Layout Probe")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(AccessibilityID.VideoReview.root)
                .accessibilityValue(probeValue)
            }
            .safeAreaInset(edge: .top) {
                topBar(topInset: 0)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PlaybackControlsBar(
                    playback: playback,
                    analysisResult: currentSession.analysisResult,
                    issueMarkers: reviewModel.markers().map {
                        VideoTimelineView.IssueMarker(
                            id: $0.id,
                            timestamp: $0.time,
                            label: nil,
                            severity: $0.severity
                        )
                    },
                    highlightedFeedbackIds: reviewModel.highlightedMarkerIds(),
                    onMarkerTap: handleMarkerTap(_:)
                )
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .preference(key: PlaybackBarHeightKey.self, value: proxy.size.height)
                            .preference(key: PlaybackBarFrameKey.self, value: proxy.frame(in: .global))
                    }
                )
            }
            .onPreferenceChange(PlaybackBarHeightKey.self) { newValue in
                if newValue > 0 {
                    playbackBarHeight = newValue
                }
            }
            .onPreferenceChange(PlaybackBarFrameKey.self) { newValue in
                guard newValue.width > 0, newValue.height > 0 else { return }
                playbackBarFrame = newValue
            }
            .onPreferenceChange(SheetContainerFrameKey.self) { newValue in
                guard newValue.width > 0, newValue.height > 0 else { return }
                sheetContainerFrame = newValue
            }
            .onPreferenceChange(VideoSurfaceFrameKey.self) { newValue in
                guard newValue.width > 0, newValue.height > 0 else { return }
                videoSurfaceFrame = newValue
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .sheet(isPresented: $showingTechniquePicker) {
                MuayThaiTechniqueSelectionView { technique, stance in
                    showingTechniquePicker = false
                    applyTechniqueChange(technique: technique, stance: stance)
                }
            }
            .sheet(isPresented: $showingShareSheet) {
                ActivityShareSheet(items: shareItems)
                    .presentationDetents([.medium, .large])
            }
            .overlay(alignment: .top) {
                if isExportingHighlight {
                    highlightExportToast
                        .padding(.top, 64)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(CoachTheme.Motion.quick, value: isExportingHighlight)
            .alert(
                "Couldn't Export Highlight Clip",
                isPresented: Binding(
                    get: { highlightExportError != nil },
                    set: { isPresented in
                        if !isPresented { highlightExportError = nil }
                    }
                )
            ) {
                Button("OK", role: .cancel) {
                    highlightExportError = nil
                }
            } message: {
                Text(highlightExportError ?? "Please try again.")
            }
            .confirmationDialog(
                "Delete this session?",
                isPresented: $showingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Session", role: .destructive) {
                    sessionManager.deleteSession(currentSession)
                    if let onExit {
                        onExit()
                    } else {
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes the recorded video and analysis from this device.")
            }
        }
        .onAppear {
            notes = session.notes ?? ""
            tabBarVisibility.isHidden = true
            // Sync issues from store when view appears (e.g. after analysis completes or when returning).
            let current = sessionManager.sessions.first(where: { $0.id == session.id }) ?? session
            if let result = current.analysisResult {
                reviewModel.setAnalysisResult(result)
            }
        }
        .onDisappear {
            highlightExportTask?.cancel()
            highlightExportTask = nil
            tabBarVisibility.isHidden = false
        }
        .onReceive(playback.$currentTime) { newTime in
            reviewModel.updatePlayback(
                currentTime: newTime,
                isPlaying: playback.isPlaying,
                fps: playback.nominalFrameRate
            )
            schedulePausedCueCheck()
        }
        .onReceive(playback.$isPlaying) { _ in
            reviewModel.updatePlayback(
                currentTime: playback.currentTime,
                isPlaying: playback.isPlaying,
                fps: playback.nominalFrameRate
            )
            if playback.isPlaying {
                cueOverlay = nil
            }
            schedulePausedCueCheck()
        }
        .onChange(of: currentSession.analysisResult?.score ?? -1) { _ in
            reviewModel.setAnalysisResult(currentSession.analysisResult)
        }
        .task(id: currentSession.analysisResult?.score ?? -1) {
            if let result = currentSession.analysisResult {
                reviewModel.setAnalysisResult(result)
            }
            await maybeStartAnalysis()
        }
    }
    
    private func videoSection(constrainedHeight: CGFloat, cueTopPadding: CGFloat) -> some View {
        // Hydrated copy: pose data lives in a sidecar file and is loaded on demand.
        let current = sessionManager.currentSession(for: session)
        return VideoPlayerView(
            videoURL: session.videoURL,
            poseData: current.poseData,
            isRecordedLive: session.isRecordedLive,
            analysisResult: current.analysisResult,
            constrainedHeight: constrainedHeight,
            maxVisibleHeightRatio: 1.0,
            seekToTime: $seekToTime,
            onFullScreenToggle: { sheetState = .collapsed },
            playback: playback,
            cueOverlay: visibleCueOverlay,
            cueTopPadding: cueTopPadding,
            isFullBleed: true
        )
        .clipped()
    }

    private func topBar(topInset: CGFloat) -> some View {
        let current = sessionManager.sessions.first(where: { $0.id == session.id }) ?? session
        return HStack(spacing: 12) {
            Button(action: {
                if let onExit = onExit {
                    onExit()
                } else {
                    dismiss()
                }
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.black.opacity(0.45))
                    .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .clipShape(Circle())
                    .frame(width: 44, height: 44)
            }
            .accessibilityIdentifier(AccessibilityID.VideoReview.closeButton)
            .accessibilityLabel("Close")

            Spacer()
            
            Text(current.displayName)
                .font(.headline)
                .foregroundColor(.white)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.4), radius: 2, x: 0, y: 1)
                .accessibilityIdentifier(AccessibilityID.VideoReview.sessionTitle)
            
            Spacer()
            
            Menu {
                if FileManager.default.fileExists(atPath: current.videoURL.path) {
                    Button {
                        exportAndShareHighlightVideo(for: current)
                    } label: {
                        Label("Share Highlight Video", systemImage: "sparkles.tv")
                    }
                    .disabled(isExportingHighlight)
                }

                Button {
                    presentShareSheet(for: current, includeVideo: false)
                } label: {
                    Label("Share Score Card", systemImage: "square.and.arrow.up")
                }

                if FileManager.default.fileExists(atPath: current.videoURL.path) {
                    Button {
                        presentShareSheet(for: current, includeVideo: true)
                    } label: {
                        Label("Share Card & Raw Video", systemImage: "video.badge.plus")
                    }
                }

                Divider()

                Button(role: .destructive) {
                    showingDeleteConfirmation = true
                } label: {
                    Label("Delete Session", systemImage: "trash")
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.black.opacity(0.45))
                    .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .clipShape(Circle())
                    .frame(width: 44, height: 44)
            }
            .accessibilityIdentifier(AccessibilityID.VideoReview.shareButton)
            .accessibilityLabel("Share")
        }
        .padding(.horizontal, 16)
        .padding(.top, topInset)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [
                    Color.black.opacity(0.68),
                    Color.black.opacity(0.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("VideoReview.TopBar")
    }

    private func presentShareSheet(for session: Session, includeVideo: Bool) {
        CoachHaptics.impact(.light)
        shareItems = SessionSharePayloadBuilder.activityItems(session: session, includeVideo: includeVideo)
        showingShareSheet = true
    }

    private func exportAndShareHighlightVideo(for session: Session) {
        guard !isExportingHighlight else { return }
        CoachHaptics.impact(.light)

        // Hydrate sidecar pose data so the exported highlight renders the synchronized skeleton.
        let hydrated = sessionManager.currentSession(for: session)
        let caption = SessionSharePayloadBuilder.shareCaption(for: hydrated)

        isExportingHighlight = true
        highlightExportError = nil

        highlightExportTask = Task {
            do {
                let exportedURL = try await ShareVideoExporter.exportHighlightVideo(for: hydrated)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    isExportingHighlight = false
                    highlightExportTask = nil
                    CoachHaptics.success()
                    shareItems = [exportedURL, caption]
                    showingShareSheet = true
                }
            } catch ShareVideoExportError.cancelled {
                await MainActor.run {
                    isExportingHighlight = false
                    highlightExportTask = nil
                }
            } catch {
                await MainActor.run {
                    isExportingHighlight = false
                    highlightExportTask = nil
                    highlightExportError = error.localizedDescription
                }
            }
        }
    }

    private var highlightExportToast: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(CoachTheme.Palette.accent)
                .scaleEffect(0.9)
            Text("Rendering highlight clip...")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(red: 0.04, green: 0.047, blue: 0.063).opacity(0.92))
        .overlay(
            Capsule()
                .stroke(CoachTheme.Palette.accent.opacity(0.45), lineWidth: 1)
        )
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.45), radius: 12, x: 0, y: 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("VideoReview.HighlightExportToast")
    }

    private func analysisSheet(
        maxUp: CGFloat,
        maxDown: CGFloat,
        currentHeight: CGFloat,
        detentHeights: [AnalysisSheetState: CGFloat],
        sessionForContent: Session
    ) -> some View {
        DraggableAnalysisSheet(
            sheetState: $sheetState,
            selectedTab: $selectedTab,
            dragOffset: $dragOffset,
            minCollapsedHeight: $minCollapsedHeight,
            currentHeight: currentHeight,
            detentHeights: detentHeights,
            maxUp: maxUp,
            maxDown: maxDown,
            overviewContent: { overviewTabContent(using: sessionForContent) },
            issuesContent: {
                IssueSummaryTabView(
                    issues: reviewModel.issues,
                    selectedIssueId: reviewModel.selectedIssueId,
                    isCompact: sheetState == .medium,
                    onSelectIssue: { issue in
                        reviewModel.selectIssue(issue)
                        handleIssueSelection(issue)
                    },
                    onSelectOccurrence: { issue, occurrence in
                        reviewModel.selectOccurrence(occurrence, issueId: issue.id)
                        handleOccurrenceSelection(issue: issue, occurrence: occurrence, fromExplicitTap: true)
                    }
                )
            },
            notesContent: {
                NotesTabView(
                    notes: $notes,
                    isEditing: $isEditingNotes,
                    isCompact: sheetState == .medium,
                    onRequestExpand: {
                        withAnimation(CoachTheme.Motion.standard) {
                            sheetState = .expanded
                        }
                    },
                    onSave: saveNotes
                )
            }
        )
    }
    
    @ViewBuilder
    private var overviewTabContent: some View {
        overviewTabContent(using: session)
    }

    @ViewBuilder
    private func overviewTabContent(using session: Session) -> some View {
        if let result = session.analysisResult {
            OverviewTabView(
                analysisResult: result,
                isCompact: sheetState == .medium,
                onChangeTechnique: session.movementType == .muayThai
                    ? { showingTechniquePicker = true }
                    : nil,
                personalBestComparison: AthleteMemoryEngine.compareSession(
                    session,
                    against: sessionManager.sessions
                )
            )
        } else if isAnalyzing {
            analysisLoadingView
        } else if analysisErrorMessage != nil {
            analysisErrorView
        } else {
            Text("No analysis yet")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    
    private func saveNotes() {
        let current = sessionManager.sessions.first(where: { $0.id == session.id }) ?? session
        let updated = Session(
            id: current.id,
            movementType: current.movementType,
            technique: current.technique,
            fightStance: current.fightStance,
            videoURL: current.videoURL,
            timestamp: current.timestamp,
            analysisResult: current.analysisResult,
            poseData: current.poseData,
            notes: notes.isEmpty ? nil : notes,
            isRecordedLive: current.isRecordedLive
        )
        sessionManager.updateSession(updated)
    }

    private func handleIssueSelection(_ issue: IssueSummary) {
        let time = issue.worstOccurrence.time
        playback.performSeek(to: time)
        reviewModel.seek(to: time, fps: playback.nominalFrameRate)
        cueOverlay = reviewModel.cueOverlay(for: issue)
    }
    
    private func handleOccurrenceSelection(issue: IssueSummary, occurrence: IssueOccurrence, fromExplicitTap: Bool) {
        playback.performSeek(to: occurrence.time)
        reviewModel.seek(to: occurrence.time, fps: playback.nominalFrameRate)
        if fromExplicitTap {
            cueOverlay = reviewModel.cueOverlay(for: issue, occurrence: occurrence)
        }
    }
    
    private func handleMarkerTap(_ marker: VideoTimelineView.IssueMarker) {
        playback.performSeek(to: marker.timestamp)
        reviewModel.seek(to: marker.timestamp, fps: playback.nominalFrameRate)
        if let match = reviewModel.occurrence(at: marker.timestamp, tolerance: 0.2) {
            reviewModel.selectOccurrence(match.occurrence, issueId: match.issue.id)
            cueOverlay = reviewModel.cueOverlay(for: match.issue, occurrence: match.occurrence)
        }
    }
    
    private func schedulePausedCueCheck() {
        pausedCueTask?.cancel()
        guard !playback.isPlaying else { return }
        let pausedTime = playback.currentTime
        
        pausedCueTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            await MainActor.run {
                guard !playback.isPlaying else { return }
                guard abs(playback.currentTime - pausedTime) < 0.05 else { return }
                if let match = reviewModel.occurrence(at: pausedTime, tolerance: 0.2) {
                    cueOverlay = reviewModel.cueOverlay(for: match.issue, occurrence: match.occurrence)
                }
            }
        }
    }

    private var visibleCueOverlay: CoachingCueOverlay? {
        switch sheetState {
        case .collapsed:
            return cueOverlay
        case .medium, .expanded:
            return nil
        }
    }
    
    @ViewBuilder
    private var analysisLoadingView: some View {
        if sheetState == .medium {
            HStack(spacing: 12) {
                ProgressView()
                    .tint(CoachTheme.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Analyzing movement…")
                        .font(CoachTheme.Typography.subtitle)
                        .foregroundColor(.primary)
                    Text("Computing frame-by-frame telemetry")
                        .font(CoachTheme.Typography.meta)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        } else {
            VStack(spacing: 16) {
                ProgressView()
                    .tint(CoachTheme.Palette.accent)
                    .scaleEffect(1.2)
                Text("Analyzing your movement...")
                    .font(.headline)
                    .foregroundColor(.primary)
                Text("This may take a few moments")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    
    @ViewBuilder
    private var analysisErrorView: some View {
        if sheetState == .medium {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundColor(CoachTheme.Palette.warning)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Analysis failed")
                        .font(CoachTheme.Typography.subtitle)
                        .foregroundColor(.primary)
                    if let message = analysisErrorMessage {
                        Text(message)
                            .font(CoachTheme.Typography.meta)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)

                if session.movementType == .muayThai {
                    Button("Choose") {
                        showingTechniquePicker = true
                    }
                    .font(.caption.weight(.bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(CoachTheme.Palette.accent)
                    .clipShape(Capsule())
                    .accessibilityIdentifier("VideoReview.ChooseTechniqueButton")
                } else {
                    Button("Retry") {
                        Task { await maybeStartAnalysis(force: true) }
                    }
                    .font(.caption.weight(.bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(CoachTheme.Palette.accent)
                    .clipShape(Capsule())
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(CoachTheme.Palette.warning.opacity(0.3), lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        } else {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(CoachTheme.Palette.warning)
                    Text("Analysis failed")
                        .font(.headline)
                    if let message = analysisErrorMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    if session.movementType == .muayThai {
                        // Auto-detect failures are deterministic: retrying the same poses
                        // fails identically. Picking the technique manually is the real
                        // recovery path.
                        Button("Choose Technique") {
                            showingTechniquePicker = true
                        }
                        .buttonStyle(CoachPrimaryButtonStyle())
                        .frame(maxWidth: 240)
                        .accessibilityIdentifier("VideoReview.ChooseTechniqueButton")
                    } else {
                        Button("Try Again") {
                            Task { await maybeStartAnalysis(force: true) }
                        }
                        .buttonStyle(CoachPrimaryButtonStyle())
                        .frame(maxWidth: 200)
                    }
                }
                .padding(.vertical, 28)
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Re-analyze the existing poses with an explicitly chosen technique/stance
    /// (recovery from failed or wrong auto-detection; no re-recording needed).
    private func applyTechniqueChange(technique: MuayThaiTechnique?, stance: FightStance?) {
        let current = sessionManager.sessions.first(where: { $0.id == session.id }) ?? session
        let updated = Session(
            id: current.id,
            movementType: current.movementType,
            technique: technique,
            fightStance: stance,
            videoURL: current.videoURL,
            timestamp: current.timestamp,
            analysisResult: nil,
            poseData: current.poseData,
            notes: current.notes,
            isRecordedLive: current.isRecordedLive
        )
        sessionManager.updateSession(updated)
        analysisErrorMessage = nil
        reviewModel.setAnalysisResult(nil)
        // Mark analyzing before the forced run so the result-change-triggered
        // .task doesn't start a second concurrent analysis.
        isAnalyzing = true
        Task { await maybeStartAnalysis(force: true) }
    }
    
    private func maybeStartAnalysis(force: Bool = false) async {
        let current = sessionManager.currentSession(for: session)
        guard current.analysisResult == nil else { return }
        guard let poseData = current.poseData, !poseData.isEmpty else { return }
        guard force || !isAnalyzing else { return }
        
        await MainActor.run {
            isAnalyzing = true
            analysisErrorMessage = nil
        }
        do {
            let recording = MovementRecording(
                movementType: current.movementType,
                technique: current.technique,
                fightStance: current.fightStance,
                videoURL: current.videoURL,
                duration: 0,
                poseData: poseData
            )
            let result = try await analysisService.analyzeMovement(recording)
            let updated = Session(
                id: current.id,
                movementType: current.movementType,
                technique: current.technique,
                fightStance: current.fightStance,
                videoURL: current.videoURL,
                timestamp: current.timestamp,
                analysisResult: result,
                poseData: current.poseData,
                notes: current.notes,
                isRecordedLive: current.isRecordedLive
            )
            await MainActor.run {
                sessionManager.updateSession(updated)
            }
        } catch {
            await MainActor.run {
                analysisErrorMessage = error.localizedDescription
            }
        }
        await MainActor.run {
            isAnalyzing = false
        }
    }
    
    private func sheetHeight(for state: AnalysisSheetState, availableHeight: CGFloat) -> CGFloat {
        SheetDetentLayoutCalculator.sheetHeight(
            for: state,
            availableHeight: availableHeight,
            minCollapsedHeight: minCollapsedHeight
        )
    }

    private func layoutProbeValue(containerSize: CGSize, safeTop: CGFloat, safeBottom: CGFloat) -> String {
        let videoFrameIsReady =
            containerSize.width > 0 &&
            containerSize.height > 0 &&
            videoSurfaceFrame.width > 0 &&
            videoSurfaceFrame.height > 0 &&
            videoSurfaceFrame.minX.isFinite &&
            videoSurfaceFrame.maxX.isFinite &&
            videoSurfaceFrame.minY.isFinite &&
            videoSurfaceFrame.maxY.isFinite

        let sheetFrameIsReady =
            sheetContainerFrame.width > 0 &&
            sheetContainerFrame.height > 0 &&
            sheetContainerFrame.minY.isFinite &&
            sheetContainerFrame.maxY.isFinite

        let playbackFrameIsReady =
            playbackBarFrame.width > 0 &&
            playbackBarFrame.height > 0 &&
            playbackBarFrame.minY.isFinite &&
            playbackBarFrame.maxY.isFinite

        let ready = videoFrameIsReady && sheetFrameIsReady && playbackFrameIsReady

        let videoFrame = ready ? videoSurfaceFrame : .zero
        let sheetFrame = ready ? sheetContainerFrame : .zero
        let playbackFrame = ready ? playbackBarFrame : .zero
        let payload = VideoReviewLayoutProbePayload(
            schemaVersion: 1,
            ready: ready,
            containerWidth: roundedToTenth(containerSize.width),
            containerHeight: roundedToTenth(containerSize.height),
            safeTop: roundedToTenth(safeTop),
            safeBottom: roundedToTenth(safeBottom),
            videoMinX: roundedToTenth(videoFrame.minX),
            videoMaxX: roundedToTenth(videoFrame.maxX),
            videoMinY: roundedToTenth(videoFrame.minY),
            videoMaxY: roundedToTenth(videoFrame.maxY),
            sheetMaxY: roundedToTenth(sheetFrame.maxY),
            playbackMinY: roundedToTenth(playbackFrame.minY)
        )

        let encoder = JSONEncoder()
        guard
            let data = try? encoder.encode(payload),
            let json = String(data: data, encoding: .utf8)
        else {
            return "{\"schemaVersion\":1,\"ready\":false}"
        }
        return json
    }

    private func roundedToTenth(_ value: CGFloat) -> Double {
        guard value.isFinite else { return 0 }
        return (Double(value) * 10).rounded() / 10
    }
}

private struct PlaybackBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct PlaybackBarFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 {
            value = next
        }
    }
}

private struct SheetContainerFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 {
            value = next
        }
    }
}

private struct VideoSurfaceFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.width > 0, next.height > 0 {
            value = next
        }
    }
}

private struct VideoReviewLayoutProbePayload: Encodable {
    let schemaVersion: Int
    let ready: Bool
    let containerWidth: Double
    let containerHeight: Double
    let safeTop: Double
    let safeBottom: Double
    let videoMinX: Double
    let videoMaxX: Double
    let videoMinY: Double
    let videoMaxY: Double
    let sheetMaxY: Double
    let playbackMinY: Double
}

#if DEBUG
#Preview("Session detail") {
    let session = PreviewData.sessionWithAnalysis()
    let manager = SessionManager()
    manager.addSession(session)
    return VideoReviewLayoutView(
        session: session,
        sessionManager: manager
    )
    .environmentObject(TabBarVisibility())
    .frame(width: 393, height: 852)
}

#Preview("Session detail (no analysis)") {
    let session = PreviewData.sessionWithoutAnalysis()
    let manager = SessionManager()
    manager.addSession(session)
    return VideoReviewLayoutView(
        session: session,
        sessionManager: manager
    )
    .environmentObject(TabBarVisibility())
    .frame(width: 393, height: 852)
}
#endif

//
//  MovementMasteryHomeView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI

/// Train: your last clip with the one thing to work on, and the record button.
struct MovementMasteryHomeView: View {
    private enum ActiveSheet: Identifiable {
        case camera(MovementType)
        case videoImport(MovementType)
        case muayThaiTechnique

        var id: String {
            switch self {
            case .camera(let movement): return "camera.\(movement.rawValue)"
            case .videoImport(let movement): return "upload.\(movement.rawValue)"
            case .muayThaiTechnique: return "muayThaiTechnique"
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var sessionManager: SessionManager
    @StateObject private var cameraService: CameraService

    @State private var movement: MovementType
    @State private var activeSheet: ActiveSheet?
    @State private var pendingSession: Session?
    @State private var showingSessionDetail = false
    @State private var muayThaiMemory = MuayThaiSelectionMemory.load()

    init(sessionManager: SessionManager, cameraService: CameraService? = nil) {
        _sessionManager = StateObject(wrappedValue: sessionManager)
        _cameraService = StateObject(wrappedValue: cameraService ?? CameraService())
        // Open on whatever was filmed last.
        let recent = sessionManager.recentSessions(limit: 1).first?.movementType
        _movement = State(initialValue: recent.flatMap { MovementType.reviewable.contains($0) ? $0 : nil } ?? .squat)
    }

    private var lastSession: Session? {
        sessionManager.sessionsForMovement(movement).first
    }

    private var activeMuayThaiTechnique: MuayThaiTechnique? {
        muayThaiMemory.useAutoDetect ? nil : muayThaiMemory.technique
    }

    private var activeMuayThaiStance: FightStance? {
        muayThaiMemory.stance == .unknown ? nil : muayThaiMemory.stance
    }

    private var muayThaiConfigSummary: String {
        let technique = muayThaiMemory.useAutoDetect ? "Any strike" : muayThaiMemory.technique.displayName
        let stance = muayThaiMemory.stance == .unknown ? "either stance" : muayThaiMemory.stance.displayName
        return "\(technique), \(stance)"
    }

    var body: some View {
        NavigationStack {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    // Large text needs more room than one screen.
                    ScrollView {
                        content(cardHeight: 560)
                    }
                    .coachStatusBarCover()
                } else {
                    content(cardHeight: nil)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showingSessionDetail) {
                if let session = pendingSession {
                    SessionDetailView(
                        session: session,
                        sessionManager: sessionManager,
                        onExit: {
                            showingSessionDetail = false
                            pendingSession = nil
                        }
                    )
                }
            }
            .coachScreenContainer()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.Home.root)
            .storageErrorNotice(sessionManager, isVisible: activeSheet == nil && !showingSessionDetail)
        }
        .sheet(item: $activeSheet, onDismiss: handleSheetDismiss) { sheet in
            Group {
                switch sheet {
                case .camera(let movement):
                    CameraCaptureView(
                        movementType: movement,
                        technique: movement == .muayThai ? activeMuayThaiTechnique : nil,
                        fightStance: movement == .muayThai ? activeMuayThaiStance : nil,
                        cameraService: cameraService,
                        sessionManager: sessionManager,
                        onRecordingComplete: { _ in },
                        onSessionCreated: { session in
                            pendingSession = session
                            activeSheet = nil
                        }
                    )
                case .videoImport(let movement):
                    VideoImportView(
                        movementType: movement,
                        technique: movement == .muayThai ? activeMuayThaiTechnique : nil,
                        fightStance: movement == .muayThai ? activeMuayThaiStance : nil,
                        sessionManager: sessionManager,
                        onVideoProcessed: { _ in },
                        onSessionCreated: { session in
                            pendingSession = session
                            activeSheet = nil
                        }
                    )
                case .muayThaiTechnique:
                    MuayThaiTechniqueSelectionView { _, _ in
                        muayThaiMemory = MuayThaiSelectionMemory.load()
                        activeSheet = nil
                    }
                }
            }
            .storageErrorNotice(sessionManager)
        }
        .onAppear {
            muayThaiMemory = MuayThaiSelectionMemory.load()
        }
    }

    private func content(cardHeight: CGFloat?) -> some View {
        VStack(spacing: 16) {
            MovementSwitcher(selection: $movement, identifier: AccessibilityID.Home.movementOption)

            VStack(spacing: 16) {
                card
                    .frame(maxWidth: .infinity)
                    .frame(height: cardHeight)
                    .frame(maxHeight: cardHeight == nil ? CGFloat.infinity : nil)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .id(movement)
                    .transition(.opacity)

                if movement == .muayThai {
                    muayThaiSettings
                }
                recordRow
            }
            .padding(.horizontal, 20)
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    // MARK: - Last clip

    @ViewBuilder
    private var card: some View {
        if let session = lastSession {
            NavigationLink {
                SessionDetailView(session: session, sessionManager: sessionManager, onExit: nil)
            } label: {
                LastClipCard(session: session, sessionManager: sessionManager)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(AccessibilityID.Home.lastClip)
        } else {
            FirstClipCard(movement: movement)
                .accessibilityIdentifier(AccessibilityID.Home.firstClip)
        }
    }

    // MARK: - Record

    private var muayThaiSettings: some View {
        Button {
            CoachHaptics.selection()
            activeSheet = .muayThaiTechnique
        } label: {
            HStack(spacing: 8) {
                Text(muayThaiConfigSummary)
                    .font(.subheadline)
                    .foregroundColor(CoachTheme.Palette.muted)
                Spacer()
                Text("Change")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(CoachTheme.Palette.ink)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(AccessibilityID.Home.movementOption).\(movement.rawValue).Configure")
    }

    private var recordRow: some View {
        HStack(spacing: 12) {
            Button { launchCapture(.camera(movement)) } label: {
                Text(movement.recordTitle)
                    .font(.title3.weight(.bold))
                    .foregroundColor(CoachTheme.Palette.inverse)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(Capsule().fill(CoachTheme.Palette.ink))
            }
            .accessibilityIdentifier("\(AccessibilityID.Home.movementOption).\(movement.rawValue).Record")

            Button { launchCapture(.videoImport(movement)) } label: {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(CoachTheme.Palette.ink)
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(CoachTheme.Palette.tile))
            }
            .accessibilityLabel("Choose a video")
            .accessibilityIdentifier("\(AccessibilityID.Home.movementOption).\(movement.rawValue).Upload")
        }
        .buttonStyle(.plain)
    }

    private func launchCapture(_ sheet: ActiveSheet) {
        CoachHaptics.impact(.light)
        activeSheet = sheet
    }

    private func handleSheetDismiss() {
        if pendingSession != nil {
            showingSessionDetail = true
        }
    }
}

// MARK: - Cards

private struct LastClipCard: View {
    let session: Session
    let sessionManager: SessionManager

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct Message {
        let headline: String
        let detail: String
        let isQuote: Bool
    }

    private var message: Message {
        guard let result = session.analysisResult else {
            return Message(headline: "Not reviewed yet", detail: "Open it to see what to work on", isQuote: false)
        }
        if let fault = FormFault.all(in: result).first {
            return Message(headline: fault.lines.action, detail: fault.lines.cue, isQuote: true)
        }
        if let checks = FormFault.checksSummary(in: result) {
            return Message(headline: checks.headline, detail: checks.skipped.map { "No faults found, but \($0)" } ?? "No faults found. Film the next one.", isQuote: false)
        }
        if let problem = FormFault.clipProblem(in: result) {
            return Message(headline: problem.action, detail: problem.cue, isQuote: false)
        }
        return Message(headline: "That looked good", detail: "Nothing to fix. Film the next one.", isQuote: false)
    }

    var body: some View {
        let message = message
        let date = session.timestamp.formatted(.dateTime.month(.abbreviated).day())
        // Large text reaches further up the picture, so the dark part has to as well.
        let isLarge = dynamicTypeSize.isAccessibilitySize

        ZStack(alignment: .bottomLeading) {
            ClipStillView(session: session, sessionManager: sessionManager, bodyHeight: 0.62, centerY: 0.38)
            // Text stays white on the picture in light mode too, so the picture has to be dark under it.
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0), location: isLarge ? 0 : 0.4),
                    .init(color: .black.opacity(0.85), location: isLarge ? 0.36 : 0.74),
                    .init(color: .black, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("From your last \(session.movementType.effortName), \(date)")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.8))
                Text(message.headline)
                    .coachDisplay(48)
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.7)
                if !message.detail.isEmpty {
                    Text(message.isQuote ? "“\(message.detail)”" : message.detail)
                        .font(.title3)
                        .foregroundColor(.white.opacity(0.9))
                }
            }
            .multilineTextAlignment(.leading)
            .padding(20)
            // Past this size the words would cover the whole picture.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .overlay(alignment: .topTrailing) {
            if let score = session.score {
                CoachScoreRing(score: score, isOnVideo: true)
                    .background(Circle().fill(.black.opacity(0.35)))
                    .padding(16)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the clip")
    }
}

private struct FirstClipCard: View {
    let movement: MovementType

    private var headline: String {
        switch movement {
        case .running: return "Film your first run"
        case .muayThai: return "Film your first round"
        default: return "Film your first \(movement.displayName.lowercased())"
        }
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CoachTheme.Palette.tile
            Image(systemName: movement.icon)
                .font(.system(size: 150, weight: .regular))
                .foregroundColor(CoachTheme.Palette.line)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 110)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(headline)
                    .coachDisplay(48)
                    .foregroundColor(CoachTheme.Palette.ink)
                    .minimumScaleFactor(0.7)
                Text("Prop your phone up side-on, far enough back to fit your whole body.")
                    .font(.title3)
                    .foregroundColor(CoachTheme.Palette.muted)
            }
            .padding(20)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    MovementMasteryHomeView(sessionManager: SessionManager())
        .environmentObject(TabBarVisibility())
}

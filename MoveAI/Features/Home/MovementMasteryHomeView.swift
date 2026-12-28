//
//  MovementMasteryHomeView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI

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

    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var sessionManager: SessionManager
    @StateObject private var cameraService: CameraService

    @State private var activeSheet: ActiveSheet?
    @State private var pendingSession: Session?
    @State private var showingSessionDetail = false
    @State private var muayThaiMemory = MuayThaiSelectionMemory.load()

    init() {
        _sessionManager = StateObject(wrappedValue: SessionManager())
        _cameraService = StateObject(wrappedValue: CameraService())
    }

    init(sessionManager: SessionManager, cameraService: CameraService? = nil) {
        _sessionManager = StateObject(wrappedValue: sessionManager)
        _cameraService = StateObject(wrappedValue: cameraService ?? CameraService())
    }

    private var scoredSessions: [Session] {
        sessionManager.sessions.filter { $0.score != nil }
    }

    private var averageScore: Double? {
        guard !scoredSessions.isEmpty else { return nil }
        let total = scoredSessions.compactMap(\.score).reduce(0, +)
        return total / Double(scoredSessions.count)
    }

    private var sessionsThisWeek: Int {
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        return sessionManager.sessions.filter { $0.timestamp >= weekAgo }.count
    }

    private var latestSession: Session? {
        sessionManager.recentSessions(limit: 1).first
    }

    private var activeMuayThaiTechnique: MuayThaiTechnique? {
        muayThaiMemory.useAutoDetect ? nil : muayThaiMemory.technique
    }

    private var activeMuayThaiStance: FightStance? {
        muayThaiMemory.stance == .unknown ? nil : muayThaiMemory.stance
    }

    private var muayThaiConfigSummary: String {
        let tech = muayThaiMemory.useAutoDetect ? "Auto Detect" : muayThaiMemory.technique.displayName
        let stance = muayThaiMemory.stance == .unknown ? "Auto Stance" : muayThaiMemory.stance.displayName
        return "\(tech) · \(stance)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: CoachTheme.Surfaces.sectionSpacing) {
                    telemetryHeroCard
                    trainMovementsSection

                    if !sessionManager.sessions.isEmpty {
                        recentActivitySection
                    }

                    roadmapFooterCard
                }
                .padding(.horizontal, CoachTheme.Surfaces.screenHorizontalPadding)
                .padding(.vertical, CoachTheme.Surfaces.screenVerticalPadding)
            }
            .navigationTitle("MoveAI")
            .navigationBarTitleDisplayMode(.large)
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
            .coachNavigationChrome()
            .coachScreenContainer()
            .accessibilityIdentifier(AccessibilityID.Home.root)
        }
        .sheet(item: $activeSheet, onDismiss: handleSheetDismiss) { sheet in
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
        .onAppear {
            muayThaiMemory = MuayThaiSelectionMemory.load()
        }
    }

    // MARK: - Telemetry Hero

    private var telemetryHeroCard: some View {
        CoachCard(elevated: true) {
            if let avg = averageScore {
                HStack(spacing: 16) {
                    CoachScoreRing(score: avg, size: 74, lineWidth: 6.5)

                    VStack(alignment: .leading, spacing: 6) {
                        CoachEyebrow(text: "Form Telemetry", color: CoachTheme.Palette.accentForeground(for: colorScheme))

                        Text("Avg Form Score")
                            .font(CoachTheme.Typography.cardTitle)

                        HStack(spacing: 14) {
                            Label("\(sessionsThisWeek) this wk", systemImage: "flame.fill")
                                .font(CoachTheme.Typography.meta)
                                .foregroundColor(.secondary)

                            Label("\(sessionManager.sessions.count) total", systemImage: "video.fill")
                                .font(CoachTheme.Typography.meta)
                                .foregroundColor(.secondary)
                        }
                    }

                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    CoachEyebrow(text: "On-Device Biomechanics", color: CoachTheme.Palette.accentForeground(for: colorScheme))

                    Text("Film. Analyze. Improve.")
                        .font(CoachTheme.Typography.sectionTitle)

                    Text("Pick a movement below to record live or import a clip for instant form telemetry.")
                        .font(CoachTheme.Typography.body)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Home.welcomeHeader)
    }

    // MARK: - Working Movements

    private var trainMovementsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    CoachEyebrow(text: "Ready to Analyze")
                    Text("Start Session")
                        .font(CoachTheme.Typography.title)
                }
                Spacer()
            }

            AthleticMovementCard(
                movement: .squat,
                eyebrow: "POWERLIFTING",
                subtitle: "Depth, torso lean, knee tracking & bar path",
                accentTint: CoachTheme.Palette.accent,
                onRecord: { launchCapture(.camera(.squat)) },
                onUpload: { launchCapture(.videoImport(.squat)) }
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(AccessibilityID.Home.movementOption).\(MovementType.squat.rawValue)")

            AthleticMovementCard(
                movement: .muayThai,
                eyebrow: "COMBAT SPORTS",
                subtitle: "Jab, cross, roundhouse kick & guard mechanics",
                accentTint: CoachTheme.Palette.energy,
                configPillText: muayThaiConfigSummary,
                onConfigTap: {
                    CoachHaptics.selection()
                    activeSheet = .muayThaiTechnique
                },
                onRecord: { launchCapture(.camera(.muayThai)) },
                onUpload: { launchCapture(.videoImport(.muayThai)) }
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(AccessibilityID.Home.movementOption).\(MovementType.muayThai.rawValue)")

            AthleticMovementCard(
                movement: .running,
                eyebrow: "ENDURANCE",
                subtitle: "Cadence, posture, foot strike & stride efficiency",
                accentTint: CoachTheme.Palette.success,
                onRecord: { launchCapture(.camera(.running)) },
                onUpload: { launchCapture(.videoImport(.running)) }
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(AccessibilityID.Home.movementOption).\(MovementType.running.rawValue)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Home.startSessionSection)
    }

    // MARK: - Recent Sessions

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    CoachEyebrow(text: "Activity Log")
                    Text("Recent Sessions")
                        .font(CoachTheme.Typography.title)
                }

                Spacer()

                NavigationLink(destination: SessionHistoryView(sessionManager: sessionManager, wrapsInNavigationStack: false)) {
                    HStack(spacing: 4) {
                        Text("View All")
                            .font(CoachTheme.Typography.meta.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                }
                .accessibilityIdentifier(AccessibilityID.Home.viewAllButton)
            }

            VStack(spacing: 10) {
                ForEach(sessionManager.recentSessions(limit: 3)) { session in
                    NavigationLink(destination: SessionDetailView(session: session, sessionManager: sessionManager, onExit: nil)) {
                        RecentSessionCard(session: session)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Home.recentSessions)
    }

    // MARK: - Compact Roadmap Footer

    private var roadmapFooterCard: some View {
        CoachCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CoachEyebrow(text: "In Development")
                    Spacer()
                    Text("COMING SOON")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                        .clipShape(Capsule())
                }

                Text("Deadlift · Bench Press · Olympic Lifting · Bodyweight")
                    .font(CoachTheme.Typography.meta)
                    .foregroundColor(.secondary)
            }
        }
        .opacity(0.85)
    }

    // MARK: - Actions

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

// MARK: - Athletic Movement Card

private struct AthleticMovementCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let movement: MovementType
    let eyebrow: String
    let subtitle: String
    let accentTint: Color
    var configPillText: String? = nil
    var onConfigTap: (() -> Void)? = nil
    let onRecord: () -> Void
    let onUpload: () -> Void

    var body: some View {
        CoachCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(accentTint.opacity(colorScheme == .dark ? 0.16 : 0.12))
                            .frame(width: 44, height: 44)
                        Image(systemName: movement.icon)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(accentTint)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        CoachEyebrow(text: eyebrow, color: accentTint)

                        Text(movement.displayName)
                            .font(CoachTheme.Typography.cardTitle)
                            .foregroundColor(.primary)

                        Text(subtitle)
                            .font(CoachTheme.Typography.meta)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)
                }

                if let configPillText, let onConfigTap {
                    Button(action: onConfigTap) {
                        HStack(spacing: 6) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(accentTint)
                            Text(configPillText)
                                .font(CoachTheme.Typography.caption)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Spacer()
                            Text("Configure")
                                .font(CoachTheme.Typography.caption)
                                .foregroundColor(accentTint)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(accentTint)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("Home.Movement.\(movement.rawValue).Configure")
                }

                HStack(spacing: 10) {
                    Button(action: onRecord) {
                        HStack(spacing: 6) {
                            Image(systemName: "video.fill")
                                .font(.caption.weight(.bold))
                            Text("Record")
                                .font(CoachTheme.Typography.meta.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .foregroundColor(Color(red: 0.04, green: 0.05, blue: 0.07))
                        .background(accentTint)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("Home.Movement.\(movement.rawValue).Record")

                    Button(action: onUpload) {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.caption.weight(.bold))
                            Text("Upload Clip")
                                .font(CoachTheme.Typography.meta.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .foregroundColor(.primary)
                        .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("Home.Movement.\(movement.rawValue).Upload")
                }
            }
        }
    }
}

struct RecentSessionCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let session: Session

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(CoachTheme.Palette.secondarySurface(for: colorScheme))
                    .frame(width: 40, height: 40)

                Image(systemName: session.movementType.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(session.displayName)
                    .font(CoachTheme.Typography.subtitle)
                    .foregroundColor(.primary)

                Text(session.formattedDate)
                    .font(CoachTheme.Typography.meta)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if let score = session.score {
                CoachChip(
                    title: "\(Int(score.rounded()))",
                    tint: CoachTheme.Palette.scoreColor(score)
                )
            } else {
                CoachChip(title: "Pending", tint: CoachTheme.Palette.warning)
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: CoachTheme.Corners.card, style: .continuous)
                .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: CoachTheme.Corners.card, style: .continuous)
                .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
        )
    }
}

#Preview {
    MovementMasteryHomeView(sessionManager: SessionManager())
        .environmentObject(TabBarVisibility())
        .preferredColorScheme(.dark)
}

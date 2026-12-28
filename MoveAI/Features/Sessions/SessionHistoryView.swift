//
//  SessionHistoryView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI
import AVFoundation

struct SessionHistoryView: View {
    @ObservedObject var sessionManager: SessionManager
    @State private var selectedMovement: MovementType?
    @State private var sessionPendingDeletion: Session?
    let errorMessage: String?
    let notesLineLimit: Int?
    let wrapsInNavigationStack: Bool

    init(
        sessionManager: SessionManager,
        errorMessage: String? = nil,
        notesLineLimit: Int? = 1,
        wrapsInNavigationStack: Bool = true
    ) {
        self.sessionManager = sessionManager
        self.errorMessage = errorMessage
        self.notesLineLimit = notesLineLimit
        self.wrapsInNavigationStack = wrapsInNavigationStack
    }

    var body: some View {
        if wrapsInNavigationStack {
            NavigationStack {
                content
            }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: CoachTheme.Surfaces.groupSpacing) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterButton(
                        title: "All",
                        isSelected: selectedMovement == nil,
                        action: {
                            CoachHaptics.selection()
                            selectedMovement = nil
                        }
                    )

                    ForEach(orderedFilterMovements) { movement in
                        FilterButton(
                            title: movement.displayName,
                            isSelected: selectedMovement == movement,
                            action: {
                                CoachHaptics.selection()
                                selectedMovement = movement
                            }
                        )
                    }
                }
                .padding(.horizontal, CoachTheme.Surfaces.screenHorizontalPadding)
            }
            .padding(.top, 8)

            if let errorMessage = errorMessage {
                errorStateView(errorMessage)
            } else if filteredSessions.isEmpty {
                emptyStateView
            } else {
                sessionsList
            }
        }
        .navigationTitle("Session History")
        .navigationBarTitleDisplayMode(.large)
        .coachNavigationChrome()
        .coachScreenContainer()
        .accessibilityIdentifier(AccessibilityID.SessionHistory.root)
        .alert(
            "Storage problem",
            isPresented: Binding(
                get: { sessionManager.lastStorageError != nil },
                set: { if !$0 { sessionManager.lastStorageError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sessionManager.lastStorageError ?? "")
        }
    }

    private var orderedFilterMovements: [MovementType] {
        let active: [MovementType] = [.squat, .muayThai, .running]
        let remaining = MovementType.allCases.filter { !active.contains($0) }
        return active + remaining
    }

    private var filteredSessions: [Session] {
        if let selectedMovement = selectedMovement {
            return sessionManager.sessionsForMovement(selectedMovement)
        } else {
            return sessionManager.sessions.sorted { $0.timestamp > $1.timestamp }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: CoachTheme.Surfaces.sectionSpacing) {
            Spacer()

            CoachCard {
                VStack(spacing: 14) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundColor(.secondary)

                    Text("No Sessions Yet")
                        .font(CoachTheme.Typography.title)

                    Text("Record or upload a clip from Train to start tracking your form telemetry.")
                        .font(CoachTheme.Typography.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .padding(.horizontal, CoachTheme.Surfaces.screenHorizontalPadding)

            Spacer()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.SessionHistory.emptyState)
    }

    private var sessionsList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                Text("")
                    .frame(height: 0)
                    .accessibilityHidden(false)
                    .accessibilityIdentifier(AccessibilityID.SessionHistory.list)

                ForEach(filteredSessions) { session in
                    NavigationLink(destination: SessionDetailView(session: session, sessionManager: sessionManager, onExit: nil)) {
                        SessionCard(session: session, notesLineLimit: notesLineLimit)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            sessionPendingDeletion = session
                        } label: {
                            Label("Delete Session", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, CoachTheme.Surfaces.screenHorizontalPadding)
            .padding(.vertical, CoachTheme.Surfaces.rowVerticalPadding)
        }
        .confirmationDialog(
            "Delete this session?",
            isPresented: Binding(
                get: { sessionPendingDeletion != nil },
                set: { if !$0 { sessionPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Session", role: .destructive) {
                if let session = sessionPendingDeletion {
                    sessionManager.deleteSession(session)
                    sessionPendingDeletion = nil
                    CoachHaptics.impact(.medium)
                }
            }
            Button("Cancel", role: .cancel) {
                sessionPendingDeletion = nil
            }
        } message: {
            Text("This permanently deletes the video and form analysis from this device.")
        }
    }

    private func errorStateView(_ message: String) -> some View {
        VStack(spacing: CoachTheme.Surfaces.sectionSpacing) {
            Spacer()

            CoachCard {
                VStack(spacing: CoachTheme.Surfaces.groupSpacing) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 42))
                        .foregroundColor(CoachTheme.Palette.warning)

                    Text("Unable to Load Sessions")
                        .font(CoachTheme.Typography.title)

                    Text(message)
                        .font(CoachTheme.Typography.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    Button("Try Again") {
                        // Retry callback placeholder
                    }
                    .buttonStyle(CoachPrimaryButtonStyle())
                    .accessibilityIdentifier(AccessibilityID.SessionHistory.tryAgainButton)
                }
            }
            .padding(.horizontal, CoachTheme.Surfaces.screenHorizontalPadding)

            Spacer()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.SessionHistory.errorState)
    }
}

struct FilterButton: View {
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            CoachChip(
                title: title,
                tint: isSelected ? CoachTheme.Palette.accentForeground(for: colorScheme) : .secondary
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(AccessibilityID.SessionHistory.filterButton).\(title)")
    }
}

struct SessionCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let session: Session
    let notesLineLimit: Int?

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CoachTheme.Palette.secondarySurface(for: colorScheme))
                    .frame(width: 44, height: 44)

                Image(systemName: session.movementType.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(session.displayName)
                    .font(CoachTheme.Typography.subtitle)
                    .foregroundColor(.primary)

                Text(session.formattedDate)
                    .font(CoachTheme.Typography.meta)
                    .foregroundColor(.secondary)

                if let notes = session.notes, !notes.isEmpty {
                    Text(notes)
                        .font(CoachTheme.Typography.meta)
                        .foregroundColor(.secondary)
                        .lineLimit(notesLineLimit)
                }
            }

            Spacer()

            if let score = session.score {
                VStack(spacing: 2) {
                    Text("\(Int(score.rounded()))")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(CoachTheme.Palette.scoreColor(score))

                    CoachEyebrow(text: "Score")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                VStack(spacing: 2) {
                    Image(systemName: "clock")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(CoachTheme.Palette.warning)

                    Text("Pending")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(CoachTheme.Palette.secondarySurface(for: colorScheme))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary.opacity(0.7))
        }
        .padding(CoachTheme.Surfaces.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: CoachTheme.Corners.card, style: .continuous)
                .fill(CoachTheme.Palette.surfaceFill(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: CoachTheme.Corners.card, style: .continuous)
                .stroke(CoachTheme.Palette.stroke(for: colorScheme), lineWidth: 1)
        )
        .accessibilityIdentifier("\(AccessibilityID.SessionHistory.sessionCard).\(session.id.uuidString)")
    }
}

struct SessionDetailView: View {
    let session: Session
    @ObservedObject var sessionManager: SessionManager
    let onExit: (() -> Void)?

    var body: some View {
        let currentSession = sessionManager.sessions.first(where: { $0.id == session.id }) ?? session
        VideoReviewLayoutView(
            session: currentSession,
            sessionManager: sessionManager,
            onExit: onExit
        )
    }
}

#Preview {
    SessionHistoryView(sessionManager: SessionManager())
        .environmentObject(TabBarVisibility())
        .preferredColorScheme(.dark)
}

#if DEBUG
#Preview("Session detail (standalone)") {
    SessionDetailView(
        session: PreviewData.sessionWithAnalysis(),
        sessionManager: SessionManager(),
        onExit: nil
    )
    .environmentObject(TabBarVisibility())
    .preferredColorScheme(.dark)
}
#endif

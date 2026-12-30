//
//  SessionHistoryView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI

/// Every clip, newest first.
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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                WordSwitcher(options: filterOptions, selection: $selectedMovement)
                    .padding(.bottom, 16)

                Group {
                    if let errorMessage {
                        errorState(errorMessage)
                    } else if filteredSessions.isEmpty {
                        emptyState
                    } else {
                        list
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .coachStatusBarCover()
        .toolbar(.hidden, for: .navigationBar)
        .coachScreenContainer()
        .accessibilityElement(children: .contain)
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
        .confirmationDialog(
            "Delete this clip?",
            isPresented: Binding(
                get: { sessionPendingDeletion != nil },
                set: { if !$0 { sessionPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Clip", role: .destructive) {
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
            Text("This permanently deletes the video and what was found in it from this phone.")
        }
    }

    // MARK: - Filter

    /// Everything, then each movement there is a clip of.
    private var filterOptions: [WordSwitcher<MovementType?>.Option] {
        let filmed = Set(sessionManager.sessions.map(\.movementType))
        let others = MovementType.allCases.filter { !MovementType.reviewable.contains($0) }
        let movements = (MovementType.reviewable + others).filter { filmed.contains($0) || $0 == selectedMovement }
        return [.init(value: nil, title: "All", identifier: "\(AccessibilityID.SessionHistory.filterButton).All")]
            + movements.map {
                .init(
                    value: $0,
                    title: $0.displayName,
                    identifier: "\(AccessibilityID.SessionHistory.filterButton).\($0.displayName)"
                )
            }
    }

    private var filteredSessions: [Session] {
        sessionManager.sessions
            .filter { selectedMovement == nil || $0.movementType == selectedMovement }
            .sorted { $0.timestamp > $1.timestamp }
    }

    private struct Month: Identifiable {
        let start: Date
        let sessions: [Session]
        var id: Date { start }
    }

    private var months: [Month] {
        let calendar = Calendar.current
        return Dictionary(grouping: filteredSessions) { session in
            calendar.dateInterval(of: .month, for: session.timestamp)?.start ?? session.timestamp
        }
        .map { Month(start: $0.key, sessions: $0.value) }
        .sorted { $0.start > $1.start }
    }

    private func title(of month: Month) -> String {
        Calendar.current.isDate(month.start, equalTo: Date(), toGranularity: .year)
            ? month.start.formatted(.dateTime.month(.wide))
            : month.start.formatted(.dateTime.month(.wide).year())
    }

    // MARK: - Clips

    private var list: some View {
        // Lazy, because every row loads a picture from its video.
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(months) { month in
                Text(title(of: month))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(CoachTheme.Palette.muted)
                    .padding(.top, month.id == months.first?.id ? 0 : 20)
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)

                ForEach(month.sessions) { session in
                    NavigationLink {
                        SessionDetailView(session: session, sessionManager: sessionManager, onExit: nil)
                    } label: {
                        SessionCard(session: session, sessionManager: sessionManager, notesLineLimit: notesLineLimit)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            sessionPendingDeletion = session
                        } label: {
                            Label("Delete Clip", systemImage: "trash")
                        }
                    }
                    .accessibilityIdentifier("\(AccessibilityID.SessionHistory.sessionCard).\(session.id.uuidString)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.SessionHistory.list)
    }

    // MARK: - Nothing to show

    private var emptyState: some View {
        CoachHeadline(
            text: "No clips yet",
            detail: "Record or choose one in Train and it will show up here.",
            size: 48
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.SessionHistory.emptyState)
    }

    private func errorState(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            CoachHeadline(text: "Couldn't load your clips", detail: message, size: 48)
            Button("Try again") {
                // Retry callback placeholder
            }
            .buttonStyle(CoachPrimaryButtonStyle())
            .accessibilityIdentifier(AccessibilityID.SessionHistory.tryAgainButton)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.SessionHistory.errorState)
    }
}

/// One clip in the list: its picture, what stood out, and the score.
struct SessionCard: View {
    let session: Session
    let sessionManager: SessionManager
    let notesLineLimit: Int?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let message = FormFault.historyCardMessage(in: session.analysisResult)
        HStack(alignment: .center, spacing: 14) {
            ClipStillView(session: session, sessionManager: sessionManager, bodyHeight: 0.8, lineWidth: 1.8)
                .frame(width: 78, height: 104)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(message.headline)
                    .coachDisplay(24, relativeTo: .title2)
                    .foregroundColor(CoachTheme.Palette.ink)
                if let skipped = message.skipped {
                    Text(skipped)
                        .font(.subheadline)
                        .foregroundColor(CoachTheme.Palette.muted)
                }
                Text("\(session.displayName.replacingOccurrences(of: " - ", with: ", ")), \(date)")
                    .font(.subheadline)
                    .foregroundColor(CoachTheme.Palette.muted)
                if let notes = session.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.subheadline)
                        .foregroundColor(CoachTheme.Palette.muted)
                        .lineLimit(notesLineLimit)
                }
                if dynamicTypeSize.isAccessibilitySize { score }
            }
            .multilineTextAlignment(.leading)

            Spacer(minLength: 4)
            if !dynamicTypeSize.isAccessibilitySize { score }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the clip")
    }

    private var date: String {
        session.timestamp.formatted(.dateTime.month(.abbreviated).day())
    }

    @ViewBuilder
    private var score: some View {
        if let score = session.score {
            Text("\(Int(score.rounded()))")
                .coachDisplay(34)
                .monospacedDigit()
                .foregroundColor(CoachTheme.Palette.ink)
                .accessibilityLabel("Score \(Int(score.rounded()))")
        } else if session.hasAnalysis {
            Text("No score")
                .font(.subheadline)
                .foregroundColor(CoachTheme.Palette.muted)
        }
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
}

#if DEBUG
#Preview("Session detail (standalone)") {
    SessionDetailView(
        session: PreviewData.sessionWithAnalysis(),
        sessionManager: SessionManager(),
        onExit: nil
    )
    .environmentObject(TabBarVisibility())
}
#endif

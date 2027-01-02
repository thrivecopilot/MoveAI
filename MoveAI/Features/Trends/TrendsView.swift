import SwiftUI

/// Are you getting better? The first clip against the latest, the score line, and each fault's status.
struct TrendsView: View {
    @EnvironmentObject private var sessionManager: SessionManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var movement: MovementType = .squat
    @State private var hasPickedMovement = false
    @State private var openedFault: ProgressStory.FaultRow?

    private var story: ProgressStory {
        ProgressStory.build(sessions: sessionManager.sessions, movement: movement)
    }

    var body: some View {
        let story = story
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    MovementSwitcher(selection: $movement, identifier: AccessibilityID.Trends.filterMovement)

                    VStack(alignment: .leading, spacing: 24) {
                        header(story)
                        if let latest = story.latest {
                            clips(first: story.first, latest: latest)
                        }
                        if story.scores.count > 1 {
                            ScoreLine(scores: story.scores)
                                .frame(height: 72)
                                .accessibilityIdentifier(AccessibilityID.Trends.scoreLine)
                        }
                        if story.latest != nil {
                            faultList(story)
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
            .accessibilityIdentifier(AccessibilityID.Trends.root)
            .storageErrorNotice(sessionManager, isVisible: openedFault == nil)
        }
        .sheet(item: $openedFault) { row in
            FaultDetailSheet(kind: row.kind, lines: row.lines, movement: movement)
                .storageErrorNotice(sessionManager)
        }
        .onAppear(perform: pickMovement)
    }

    /// Opens on whatever was filmed last.
    private func pickMovement() {
        guard !hasPickedMovement else { return }
        hasPickedMovement = true
        if let recent = sessionManager.recentSessions(limit: 1).first?.movementType,
           MovementType.reviewable.contains(recent) {
            movement = recent
        }
    }

    // MARK: - Headline

    @ViewBuilder
    private func header(_ story: ProgressStory) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(story.headline())
                .coachDisplay(48)
                .foregroundColor(CoachTheme.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(AccessibilityID.Trends.headline)
            if let hint = hint(for: story) {
                Text(hint)
                    .font(.body)
                    .foregroundColor(CoachTheme.Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func hint(for story: ProgressStory) -> String? {
        if story.latest == nil {
            return "Film two clips from the same angle and you'll see them side by side here."
        }
        if story.lacksComparableEarlierRun {
            return "No earlier run has the same recorded gait checks. Film your whole body from the same angle to compare runs."
        }
        if story.first == nil {
            return "Film another from the same angle to see what changed."
        }
        return nil
    }

    // MARK: - Then and now

    private func clips(first: Session?, latest: Session) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let first {
                clip(first)
            }
            clip(latest)
            if first == nil {
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
        }
    }

    private func clip(_ session: Session) -> some View {
        NavigationLink {
            SessionDetailView(session: session, sessionManager: sessionManager, onExit: nil)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ClipStillView(session: session, sessionManager: sessionManager, bodyHeight: 0.78, lineWidth: 2.5)
                    .aspectRatio(169 / 232, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                // Half a screen is too narrow for both at the largest text sizes.
                let caption = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                caption {
                    if let score = session.score {
                        Text("\(Int(score.rounded()))")
                            .coachDisplay(36)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundColor(CoachTheme.Palette.ink)
                    }
                    Text(session.timestamp.formatted(.dateTime.month(.abbreviated).day()))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .font(.subheadline)
                        .foregroundColor(CoachTheme.Palette.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(clipLabel(session))
        .accessibilityHint("Opens the clip")
    }

    private func clipLabel(_ session: Session) -> String {
        let date = session.timestamp.formatted(date: .long, time: .omitted)
        guard let score = session.score else { return date }
        return "\(date), score \(Int(score.rounded()))"
    }

    // MARK: - Faults

    @ViewBuilder
    private func faultList(_ story: ProgressStory) -> some View {
        if let message = story.emptyFaultsMessage {
            Text(message)
                .font(.body)
                .foregroundColor(CoachTheme.Palette.muted)
        } else {
            VStack(spacing: 0) {
                ForEach(story.faults) { row in
                    Button { openedFault = row } label: { faultRow(row) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("\(AccessibilityID.Trends.fixCard).\(row.kind.rawValue)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.Trends.troubleAreaList)
        }
    }

    private func faultRow(_ row: ProgressStory.FaultRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Circle()
                .fill(row.isActive ? CoachTheme.Palette.fix : CoachTheme.Palette.ink)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.lines.fault)
                    .font(.headline)
                    .foregroundColor(CoachTheme.Palette.ink)
                Text(row.isActive ? "“\(row.detail)”" : row.detail)
                    .font(.subheadline)
                    .foregroundColor(CoachTheme.Palette.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            Text(row.count)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundColor(CoachTheme.Palette.muted)
        }
        .padding(.vertical, 16)
        .overlay(alignment: .top) {
            Rectangle().fill(CoachTheme.Palette.line).frame(height: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Scores over time as one plain line, with the latest marked.
private struct ScoreLine: View {
    let scores: [Double]

    var body: some View {
        GeometryReader { geometry in
            let points = points(in: geometry.size)
            Path { path in
                path.addLines(points)
            }
            .stroke(CoachTheme.Palette.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if let last = points.last {
                Circle()
                    .fill(CoachTheme.Palette.ink)
                    .frame(width: 12, height: 12)
                    .position(last)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Score over \(scores.count) clips")
        .accessibilityValue(scores.map { "\(Int($0.rounded()))" }.joined(separator: ", "))
    }

    private func points(in size: CGSize) -> [CGPoint] {
        let inset: CGFloat = 6
        let low = scores.min() ?? 0
        // A small change should look small, so the line spans at least 10 points.
        let range = max((scores.max() ?? 0) - low, 10)
        let width = size.width - inset * 2
        let height = size.height - inset * 2
        return scores.enumerated().map { index, score in
            CGPoint(
                x: inset + width * CGFloat(index) / CGFloat(max(scores.count - 1, 1)),
                y: inset + height * (1 - CGFloat((score - low) / range))
            )
        }
    }
}

#Preview {
    TrendsView()
        .environmentObject(SessionManager())
        .environmentObject(TabBarVisibility())
}

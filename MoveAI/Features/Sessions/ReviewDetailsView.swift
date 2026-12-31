import SwiftUI

/// Details over the video: every fault, the set, notes, and how well the clip could be read.
/// One section is open at a time.
struct ReviewDetailsView: View {
    let session: Session
    let sessionManager: SessionManager
    let faults: [FormFault]
    let comparison: SessionComparisonInsight?
    /// Plays the moment in slow motion.
    let onWatch: (FormFault, FormFeedback) -> Void
    let onSaveNotes: (String) -> Void
    /// Set for Muay Thai, where the strike can be corrected.
    let onChangeTechnique: ((MuayThaiTechnique?, FightStance?) -> Void)?

    @State private var openSection: String?
    @State private var notes: String
    @State private var explainedFault: FormFault?
    @State private var showingTechniquePicker = false
    @FocusState private var isEditingNotes: Bool

    private static let notesSection = "notes"
    private static let clipSection = "clip"
    private static let winsSection = "wins"
    private static let checksSection = "checks"

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var checkMarkWidth: CGFloat = 20

    init(
        session: Session,
        sessionManager: SessionManager,
        faults: [FormFault],
        comparison: SessionComparisonInsight?,
        opensNotes: Bool = false,
        openFault: String? = nil,
        onWatch: @escaping (FormFault, FormFeedback) -> Void,
        onSaveNotes: @escaping (String) -> Void,
        onChangeTechnique: ((MuayThaiTechnique?, FightStance?) -> Void)?
    ) {
        self.session = session
        self.sessionManager = sessionManager
        self.faults = faults
        self.comparison = comparison
        self.onWatch = onWatch
        self.onSaveNotes = onSaveNotes
        self.onChangeTechnique = onChangeTechnique
        _notes = State(initialValue: session.notes ?? "")
        _openSection = State(initialValue: opensNotes ? Self.notesSection : openFault ?? faults.first?.id ?? Self.checksSection)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let result = session.analysisResult {
                    summary(result)
                        .padding(.bottom, 20)
                    ForEach(faults) { fault in
                        faultSection(fault)
                    }
                    if faults.isEmpty && result.reliableScore != nil {
                        Text(noFaultsText(result))
                            .font(.body)
                            .foregroundColor(CoachTheme.Palette.muted)
                            .padding(.bottom, 20)
                            .accessibilityIdentifier(AccessibilityID.ReviewDetails.noFaults)
                        checksSection(result.checks)
                    } else if result.reliableScore != nil, let note = FormFault.leanCoverageNote(result.checks) {
                        // A fault in a visible rep does not make the hidden reps observable.
                        checkRow(note, symbol: "minus", isMuted: true)
                            .padding(.bottom, 20)
                    }
                    let wins = result.reliableScore != nil ? result.feedback.filter { $0.severity == .good || $0.severity == .excellent } : []
                    if !wins.isEmpty {
                        section(Self.winsSection, title: "What went well") {
                            ForEach(wins) { paragraph($0.message) }
                        }
                    }
                }
                notesSection
                if session.analysisResult != nil {
                    clipSection
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(CoachTheme.Palette.background)
        .onDisappear(perform: saveNotes)
        .sheet(item: $explainedFault) { fault in
            if let kind = fault.kind {
                FaultDetailSheet(kind: kind, lines: fault.lines, movement: session.movementType)
                    .storageErrorNotice(sessionManager)
            }
        }
        .sheet(isPresented: $showingTechniquePicker) {
            MuayThaiTechniqueSelectionView { technique, stance in
                showingTechniquePicker = false
                onChangeTechnique?(technique, stance)
            }
            .storageErrorNotice(sessionManager)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.ReviewDetails.root)
        .storageErrorNotice(sessionManager, isVisible: explainedFault == nil && !showingTechniquePicker)
    }

    // MARK: - Summary

    private func summary(_ result: AnalysisResult) -> some View {
        HStack(spacing: 16) {
            if let score = result.reliableScore {
                CoachScoreRing(score: score, size: 64, lineWidth: 5)
            }
            VStack(alignment: .leading, spacing: 3) {
                if result.reliableScore == nil {
                    Text("No score")
                        .font(.headline)
                        .foregroundColor(CoachTheme.Palette.ink)
                    Text(FormFault.wasTooFarAway(result)
                         ? "You were too far away to judge form. Move closer and film again."
                         : "Not enough visible to judge form. Film again in good light with your whole body in frame.")
                        .font(.subheadline)
                        .foregroundColor(CoachTheme.Palette.muted)
                }
                if result.reliableScore != nil, let units = unitText(result) {
                    Text(units)
                        .font(.headline)
                        .foregroundColor(CoachTheme.Palette.ink)
                        .accessibilityIdentifier(AccessibilityID.ReviewDetails.reps)
                }
                if result.reliableScore != nil, let comparison {
                    Text(comparisonText(comparison))
                        .font(.subheadline)
                        .foregroundColor(CoachTheme.Palette.muted)
                        .accessibilityIdentifier(AccessibilityID.ReviewDetails.personalBest)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func unitText(_ result: AnalysisResult) -> String? {
        guard let summary = AnalysisSummaryBuilder.buildLegacy(from: result), summary.totalUnits > 0 else { return nil }
        switch summary.unitKind {
        case .rep: return "\(summary.goodUnits) of \(summary.totalUnits) reps looked good"
        case .strike:
            let good = "\(summary.goodUnits) of \(summary.totalUnits) strikes looked good"
            guard let unchecked = summary.uncheckedUnits, unchecked > 0 else { return good }
            return good + ". \(unchecked) not fully checked."
        case .attempt: return nil
        }
    }

    private func comparisonText(_ comparison: SessionComparisonInsight) -> String {
        let best = Int(comparison.referenceBestScore.rounded())
        if comparison.isNewPersonalBest { return "New personal best. Previous best: \(best)." }
        if comparison.isMatchedPersonalBest { return "Matched your previous best." }
        return "Best before this clip: \(best)"
    }

    // MARK: - Faults

    private func faultSection(_ fault: FormFault) -> some View {
        section(fault.id, title: fault.lines.fault, trailing: momentCount(fault), isFault: true) {
            if !fault.lines.cue.isEmpty {
                Text("“\(fault.lines.cue)”")
                    .font(.title3)
                    .foregroundColor(CoachTheme.Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let metric = FeedbackMetric.mostUseful(in: fault.worst.metrics ?? []) {
                HStack {
                    Text(metric.displayTitle)
                    Spacer()
                    Text(metric.displayValue).monospacedDigit()
                }
                .font(.subheadline)
                .foregroundColor(CoachTheme.Palette.muted)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(AccessibilityID.ReviewDetails.metric)
            }
            ForEach(fault.moments.prefix(4)) { moment in
                Button(watchTitle(moment)) { onWatch(fault, moment) }
                    .buttonStyle(CoachSecondaryButtonStyle())
            }
            if fault.kind != nil {
                Button("Why it happens, and drills") { explainedFault = fault }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(CoachTheme.Palette.ink)
                    .frame(minHeight: 44)
            }
        }
        .accessibilityIdentifier("\(AccessibilityID.ReviewDetails.fault).\(fault.id)")
    }

    private func watchTitle(_ moment: FormFeedback) -> String {
        moment.repNumber.map { "Watch rep \($0)" } ?? "Watch \(ReviewTimeline.clock(moment.timestamp))"
    }

    private func momentCount(_ fault: FormFault) -> String {
        let reps = fault.repNumbers.count
        if reps > 0 { return reps == 1 ? "1 rep" : "\(reps) reps" }
        return fault.moments.count == 1 ? "Once" : "\(fault.moments.count) times"
    }

    // MARK: - Checks

    private func noFaultsText(_ result: AnalysisResult) -> String {
        guard let checks = FormFault.checksSummary(in: result) else {
            return FormFault.clipProblem(in: result)?.cue ?? "Nothing to fix in this clip."
        }
        return checks.skipped == nil ? "No faults found." : "No faults found. A check that couldn't be judged isn't a pass."
    }

    /// Passed checks and checks that couldn't be judged, kept apart so that a skipped check
    /// never reads as a pass.
    @ViewBuilder
    private func checksSection(_ checks: FormChecks?) -> some View {
        let passed = (checks?.passed ?? []).compactMap(CheckLines.passed)
        let notJudged: [String] = (checks?.notJudged ?? []).compactMap { kind in
            if kind == .squatForwardLean, let note = FormFault.leanCoverageNote(checks) { return note }
            return CheckLines.topic(kind)
        }
        if !passed.isEmpty || !notJudged.isEmpty {
            section(Self.checksSection, title: "What was checked", trailing: passed.isEmpty ? nil : "\(passed.count) passed") {
                ForEach(passed, id: \.self) { checkRow($0, symbol: "checkmark", isMuted: false) }
                if !notJudged.isEmpty {
                    Text("Couldn't be judged from this clip")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(CoachTheme.Palette.muted)
                        .padding(.top, passed.isEmpty ? 0 : 8)
                    ForEach(notJudged, id: \.self) { checkRow($0, symbol: "minus", isMuted: true) }
                }
            }
            .accessibilityIdentifier(AccessibilityID.ReviewDetails.checks)
        }
    }

    private func checkRow(_ text: String, symbol: String, isMuted: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .foregroundColor(isMuted ? CoachTheme.Palette.muted : CoachTheme.Palette.success)
                .frame(width: checkMarkWidth)
                .accessibilityHidden(true)
            Text(text)
                .font(.body)
                .foregroundColor(isMuted ? CoachTheme.Palette.muted : CoachTheme.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Notes

    private var notesSection: some View {
        section(Self.notesSection, title: "Notes") {
            TextField("Weight, how it felt, what to try next", text: $notes, axis: .vertical)
                .font(.body)
                .lineLimit(3...8)
                .focused($isEditingNotes)
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(CoachTheme.Palette.tile)
                )
                .onChange(of: isEditingNotes) { _, isEditing in
                    if !isEditing { saveNotes() }
                }
                .accessibilityIdentifier(AccessibilityID.ReviewDetails.notesField)
            if isEditingNotes {
                Button("Done") { isEditingNotes = false }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(CoachTheme.Palette.ink)
                    .frame(minHeight: 44)
            }
        }
        .accessibilityIdentifier(AccessibilityID.ReviewDetails.notes)
    }

    private func saveNotes() {
        guard notes != (session.notes ?? "") else { return }
        onSaveNotes(notes)
    }

    // MARK: - The clip

    private var clipSection: some View {
        section(Self.clipSection, title: "About this clip") {
            ForEach(clipNotes, id: \.self) { paragraph($0) }
            if let detected = session.analysisResult?.detectedStrikeName {
                HStack {
                    Text("Read as \(detected.lowercased())")
                        .font(.body)
                        .foregroundColor(CoachTheme.Palette.ink)
                    Spacer()
                    if onChangeTechnique != nil {
                        Button("Change") { showingTechniquePicker = true }
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(CoachTheme.Palette.ink)
                            .frame(minHeight: 44)
                    }
                }
            }
        }
        .accessibilityIdentifier(AccessibilityID.ReviewDetails.clip)
    }

    private var clipNotes: [String] {
        guard let result = session.analysisResult else { return [] }
        let warnings = result.feedback
            .filter { MovementIssueResolver.resolve(for: $0)?.isAboutTheClip ?? false }
            .map(\.message)
        if !warnings.isEmpty { return warnings }
        switch (session.movementType, result.cameraAngle) {
        case (.squat, .front?):
            return ["Filmed from the front, so depth and lean weren't checked. Film side-on to include them."]
        case (.squat, .diagonal?):
            return ["Filmed at an angle, so depth and knees were checked but lean wasn't."]
        default:
            return ["The whole body was clear enough to check."]
        }
    }

    // MARK: - Building blocks

    private func section<Content: View>(
        _ id: String,
        title: String,
        trailing: String? = nil,
        isFault: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isOpen = openSection == id
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(CoachTheme.Palette.line).frame(height: 1)
            Button {
                CoachHaptics.selection()
                withAnimation(CoachTheme.Motion.standard) { openSection = isOpen ? nil : id }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if isFault {
                        Circle()
                            .fill(CoachTheme.Palette.fix)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                    }
                    // Side by side, very large text would break inside words.
                    let layout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                    layout {
                        Text(title)
                            .font(.headline)
                            .foregroundColor(CoachTheme.Palette.ink)
                            .multilineTextAlignment(.leading)
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        if let trailing {
                            Text(trailing)
                                .font(.subheadline)
                                .foregroundColor(CoachTheme.Palette.muted)
                        }
                    }
                    if dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(CoachTheme.Palette.muted)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Open" : "Closed")

            if isOpen {
                VStack(alignment: .leading, spacing: 12) {
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 20)
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .font(.body)
            .foregroundColor(CoachTheme.Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
#Preview {
    let session = PreviewData.sessionWithAnalysis()
    ReviewDetailsView(
        session: session,
        sessionManager: SessionManager(),
        faults: FormFault.all(in: session.analysisResult!),
        comparison: nil,
        onWatch: { _, _ in },
        onSaveNotes: { _ in },
        onChangeTechnique: nil
    )
}
#endif

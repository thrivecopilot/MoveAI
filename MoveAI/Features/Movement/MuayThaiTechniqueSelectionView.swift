import SwiftUI

/// Which strike is being filmed, and in which stance. Both can be left to the app.
struct MuayThaiTechniqueSelectionView: View {
    let onConfirm: (MuayThaiTechnique?, FightStance?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTechnique: MuayThaiTechnique
    @State private var selectedStance: FightStance
    @State private var useAutoDetect: Bool

    init(onConfirm: @escaping (MuayThaiTechnique?, FightStance?) -> Void) {
        self.onConfirm = onConfirm
        let memory = MuayThaiSelectionMemory.load()
        _selectedTechnique = State(initialValue: memory.technique)
        _selectedStance = State(initialValue: memory.stance)
        _useAutoDetect = State(initialValue: memory.useAutoDetect)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                CoachHeadline(text: "What are you throwing?", size: 48)
                    .padding(.trailing, 40)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Stance")
                        .font(.headline)
                        .foregroundColor(CoachTheme.Palette.ink)
                    CoachChoice(
                        options: [
                            (.unknown, "Either"),
                            (.orthodox, FightStance.orthodox.displayName),
                            (.southpaw, FightStance.southpaw.displayName),
                        ],
                        selection: $selectedStance
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(AccessibilityID.MuayThai.stancePicker)
                    Text(stanceNote)
                        .font(.subheadline)
                        .foregroundColor(CoachTheme.Palette.muted)
                }

                VStack(spacing: 0) {
                    row(
                        title: "Any strike",
                        detail: "The app finds it. Works best with one kind of strike in a clip.",
                        isSelected: useAutoDetect
                    ) {
                        useAutoDetect = true
                    }
                    .accessibilityIdentifier("\(AccessibilityID.MuayThai.techniqueRow).any")

                    ForEach(MuayThaiTechnique.allCases) { technique in
                        row(
                            title: technique.displayName,
                            // Not every strike is checked equally well, and that should be clear before filming.
                            detail: technique.analysisDepth == .early ? "New, so it checks less" : nil,
                            isSelected: !useAutoDetect && selectedTechnique == technique
                        ) {
                            useAutoDetect = false
                            selectedTechnique = technique
                        }
                        .accessibilityIdentifier("\(AccessibilityID.MuayThai.techniqueRow).\(technique.rawValue)")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 20)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Done", action: confirm)
                .buttonStyle(CoachPrimaryButtonStyle())
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(CoachTheme.Palette.background)
                .accessibilityIdentifier(AccessibilityID.MuayThai.continueButton)
        }
        .overlay(alignment: .topTrailing) {
            CoachCloseButton { dismiss() }
                .padding(.top, 20)
                .padding(.trailing, 14)
        }
        .coachScreenContainer()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.MuayThai.root)
    }

    private var stanceNote: String {
        switch selectedStance {
        case .unknown: return "The app reads it from your clip."
        case .orthodox: return "Left foot in front."
        case .southpaw: return "Right foot in front."
        }
    }

    private func row(
        title: String,
        detail: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            CoachHaptics.selection()
            action()
        } label: {
            CoachRow(title: title, detail: detail) {
                Image(systemName: "checkmark")
                    .font(.headline)
                    .foregroundColor(CoachTheme.Palette.ink)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func confirm() {
        CoachHaptics.impact(.medium)
        MuayThaiSelectionMemory(
            useAutoDetect: useAutoDetect,
            technique: selectedTechnique,
            stance: selectedStance
        ).save()
        onConfirm(
            useAutoDetect ? nil : selectedTechnique,
            selectedStance == .unknown ? nil : selectedStance
        )
    }
}

#Preview {
    MuayThaiTechniqueSelectionView { _, _ in }
}

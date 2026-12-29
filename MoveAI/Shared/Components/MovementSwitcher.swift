import SwiftUI

/// The movement names across the top of Train and Trends. The large one is selected.
struct MovementSwitcher: View {
    @Binding var selection: MovementType
    /// Each name gets this identifier followed by the movement's raw value.
    let identifier: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                ForEach(MovementType.reviewable) { movement in
                    let isSelected = movement == selection
                    Button {
                        guard !isSelected else { return }
                        CoachHaptics.selection()
                        withAnimation(CoachTheme.Motion.quick) { selection = movement }
                    } label: {
                        Text(movement.displayName)
                            .coachDisplay(32)
                            .foregroundColor(isSelected ? CoachTheme.Palette.ink : CoachTheme.Palette.faint)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("\(identifier).\(movement.rawValue)")
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

#Preview {
    @Previewable @State var selection = MovementType.squat
    MovementSwitcher(selection: $selection, identifier: "Preview")
}

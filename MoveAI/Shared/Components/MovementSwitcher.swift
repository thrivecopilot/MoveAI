import SwiftUI

/// Names across the top of a screen. The dark one is selected.
struct WordSwitcher<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        let identifier: String
        var id: String { identifier }
    }

    let options: [Option]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                ForEach(options) { option in
                    let isSelected = option.value == selection
                    Button {
                        guard !isSelected else { return }
                        CoachHaptics.selection()
                        withAnimation(CoachTheme.Motion.quick) { selection = option.value }
                    } label: {
                        Text(option.title)
                            .coachDisplay(32)
                            .foregroundColor(isSelected ? CoachTheme.Palette.ink : CoachTheme.Palette.faint)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier(option.identifier)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

/// The movements across the top of Train and Trends.
struct MovementSwitcher: View {
    @Binding var selection: MovementType
    /// Each name gets this identifier followed by the movement's raw value.
    let identifier: String

    var body: some View {
        WordSwitcher(
            options: MovementType.reviewable.map {
                .init(value: $0, title: $0.displayName, identifier: "\(identifier).\($0.rawValue)")
            },
            selection: $selection
        )
    }
}

#Preview {
    @Previewable @State var selection = MovementType.squat
    MovementSwitcher(selection: $selection, identifier: "Preview")
}

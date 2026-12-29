import SwiftUI

/// The large headline at the top of a screen.
struct CoachHeadline: View {
    let text: String
    var detail: String?
    var size: CGFloat = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .coachDisplay(size)
                // Already large. Any larger and single words no longer fit on a line.
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .foregroundColor(CoachTheme.Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(.body)
                    .foregroundColor(CoachTheme.Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A line of a list, with a thin line above it instead of a box around it.
struct CoachRow<Trailing: View>: View {
    let title: String
    var detail: String?
    var color: Color = CoachTheme.Palette.ink
    @ViewBuilder var trailing: Trailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Side by side, a large value would break the title in the middle of a word.
        let isStacked = dynamicTypeSize.isAccessibilitySize && Trailing.self == CoachRowValue.self
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(color)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundColor(CoachTheme.Palette.muted)
                }
            }
            .multilineTextAlignment(.leading)
            if !isStacked { Spacer(minLength: 8) }
            trailing
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .padding(.vertical, 14)
        .overlay(alignment: .top) {
            Rectangle().fill(CoachTheme.Palette.line).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}

extension CoachRow where Trailing == CoachRowValue {
    init(title: String, value: String) {
        self.init(title: title) { CoachRowValue(text: value) }
    }
}

extension CoachRow where Trailing == EmptyView {
    init(title: String, detail: String? = nil, color: Color = CoachTheme.Palette.ink) {
        self.init(title: title, detail: detail, color: color) { EmptyView() }
    }
}

struct CoachRowValue: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.body)
            .monospacedDigit()
            .foregroundColor(CoachTheme.Palette.muted)
    }
}

/// The round X in the corner of a sheet.
struct CoachCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(CoachTheme.Palette.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(CoachTheme.Palette.tile))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

/// Short options side by side. The filled one is selected.
struct CoachChoice<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Side by side, large words would be cut off.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            ForEach(options, id: \.value) { option in
                let isSelected = option.value == selection
                Button {
                    CoachHaptics.selection()
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(isSelected ? CoachTheme.Palette.inverse : CoachTheme.Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(isSelected ? CoachTheme.Palette.ink : CoachTheme.Palette.tile))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

#Preview {
    @Previewable @State var stance = 0
    VStack(alignment: .leading, spacing: 24) {
        CoachHeadline(text: "What are you throwing?", detail: "Pick a strike, or let the app find it.")
        CoachChoice(options: [(0, "Either"), (1, "Orthodox"), (2, "Southpaw")], selection: $stance)
        VStack(spacing: 0) {
            CoachRow(title: "Height", value: "5'10\"")
            CoachRow(title: "Delete account", color: CoachTheme.Palette.danger)
        }
    }
    .padding(20)
}

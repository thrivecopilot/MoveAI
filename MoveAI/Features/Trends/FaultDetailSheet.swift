import SafariServices
import SwiftUI

/// Everything about one fault: why it happens, what to aim for, drills and videos.
struct FaultDetailSheet: View {
    let kind: MovementIssueKind
    let lines: CoachLines
    let movement: MovementType

    @Environment(\.dismiss) private var dismiss
    @State private var openedVideo: VideoPage?

    private struct VideoPage: Identifiable {
        let url: URL
        var id: String { url.absoluteString }
    }

    private var entry: MovementCueCatalog.Entry? { MovementCueCatalog.entry(for: kind) }

    private var videos: [TrendsExpertResource] {
        TrendsExpertCatalog.resources
            .filter { $0.movement == movement && $0.issueKinds.contains(kind) }
            .sorted { $0.priority < $1.priority }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(lines.fault)
                        .coachDisplay(42)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if !lines.cue.isEmpty {
                        Text("“\(lines.cue)”")
                            .font(.title3)
                            .foregroundColor(CoachTheme.Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.trailing, 44)

                if let entry {
                    section("What happens") { paragraph(entry.oneLineDescription) }
                }
                section("Aim for") { paragraph(TrendsMappings.targetGoal(for: kind)) }

                if let drills = entry?.recommendedDrills, !drills.isEmpty {
                    section("Drills") {
                        ForEach(drills, id: \.self) { drill in
                            paragraph(drill)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 12)
                                .overlay(alignment: .bottom) { hairline }
                        }
                    }
                    .accessibilityIdentifier(AccessibilityID.Trends.faultDrills)
                }

                if !videos.isEmpty {
                    section("Watch") {
                        ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                            Button {
                                openedVideo = VideoPage(url: video.url)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(video.title)
                                            .font(.body.weight(.medium))
                                            .foregroundColor(CoachTheme.Palette.ink)
                                            .multilineTextAlignment(.leading)
                                        Text(video.creator)
                                            .font(.subheadline)
                                            .foregroundColor(CoachTheme.Palette.muted)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.up.right")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(CoachTheme.Palette.muted)
                                }
                                .padding(.vertical, 12)
                                .overlay(alignment: .bottom) { hairline }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("\(AccessibilityID.Trends.expertCard).\(index)")
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 32)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(CoachTheme.Palette.background)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(CoachTheme.Palette.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(CoachTheme.Palette.tile))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .padding(.top, 20)
            .padding(.trailing, 14)
            .accessibilityLabel("Close")
        }
        .presentationDragIndicator(.visible)
        .sheet(item: $openedVideo) { page in
            SafariSheet(url: page.url)
                .ignoresSafeArea()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Trends.faultDetail)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundColor(CoachTheme.Palette.muted)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .accessibilityElement(children: .contain)
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .font(.body)
            .foregroundColor(CoachTheme.Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var hairline: some View {
        Rectangle().fill(CoachTheme.Palette.line).frame(height: 1)
    }
}

private struct SafariSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

#Preview {
    FaultDetailSheet(
        kind: .squatDepthTooShallow,
        lines: CoachLines.lines(for: .squatDepthTooShallow)!,
        movement: .squat
    )
}

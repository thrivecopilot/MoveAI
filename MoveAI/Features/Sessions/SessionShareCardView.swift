//
//  SessionShareCardView.swift
//  MoveAI
//
//  Dark-athletic shareable telemetry card (WHOOP × Strava style) rendered via
//  ImageRenderer for 1-tap sharing to iMessage, WhatsApp, X, Instagram, etc.
//

import LinkPresentation
import SwiftUI
import UIKit

struct SessionShareCardView: View {
    let session: Session
    let analysisResult: AnalysisResult

    private let obsidianCanvas = Color(red: 0.04, green: 0.047, blue: 0.063)    // #0A0C10
    private let carbonSurface = Color(red: 0.082, green: 0.094, blue: 0.122)    // #15181F
    private let elevatedSurface = Color(red: 0.106, green: 0.125, blue: 0.165)  // #1B202A

    private var summary: AnalysisSummary? {
        AnalysisSummaryBuilder.buildLegacy(from: analysisResult)
    }

    private var scoreTier: String {
        if analysisResult.score >= 85 { return "ELITE FORM" }
        if analysisResult.score >= 75 { return "SOLID FORM" }
        if analysisResult.score >= 60 { return "BUILDING" }
        return "FOCUS AREA"
    }

    private var unitPluralLabel: String {
        guard let summary else { return "REPS" }
        switch summary.unitKind {
        case .rep: return summary.totalUnits == 1 ? "REP" : "REPS"
        case .strike: return summary.totalUnits == 1 ? "STRIKE" : "STRIKES"
        case .attempt: return summary.totalUnits == 1 ? "SEGMENT" : "SEGMENTS"
        }
    }

    private var telemetryPillText: String? {
        guard let summary, summary.totalUnits > 0 else { return nil }
        switch summary.unitKind {
        case .rep:
            return "\(summary.goodUnits)/\(summary.totalUnits) GOOD"
        case .strike:
            return "\(summary.totalUnits) \(summary.totalUnits == 1 ? "STRIKE" : "STRIKES")"
        case .attempt:
            return "\(summary.goodUnits)/\(summary.totalUnits) CLEAN"
        }
    }

    private var topFeedback: [FormFeedback] {
        Array(
            analysisResult.feedback
                .filter { $0.severity == .critical || $0.severity == .warning }
                .prefix(2)
        )
    }

    var body: some View {
        ZStack {
            // Obsidian base + subtle WHOOP × Strava diagonal telemetry glow
            obsidianCanvas

            LinearGradient(
                colors: [
                    CoachTheme.Palette.accent.opacity(0.14),
                    Color.clear,
                    CoachTheme.Palette.energy.opacity(0.10)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [
                    CoachTheme.Palette.scoreColor(analysisResult.score).opacity(0.14),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 12,
                endRadius: 240
            )

            VStack(alignment: .leading, spacing: 18) {
                // Top bar: MOVEAI wordmark + date
                HStack(alignment: .center) {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(CoachTheme.Palette.accent)
                            .frame(width: 8, height: 8)
                            .shadow(color: CoachTheme.Palette.accent.opacity(0.75), radius: 5)
                        Text("MOVEAI")
                            .font(.system(size: 13.5, weight: .black, design: .rounded))
                            .tracking(2.2)
                            .foregroundColor(.white)
                    }

                    Spacer()

                    Text(session.formattedDate.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.0)
                        .foregroundColor(.white.opacity(0.62))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.06))
                        .clipShape(Capsule())
                }

                // Movement title + discipline eyebrow
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("FORM TELEMETRY")
                            .font(.system(size: 10.5, weight: .heavy))
                            .tracking(1.6)
                            .foregroundColor(CoachTheme.Palette.accent)

                        if let telemetryPillText {
                            Text("·")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white.opacity(0.35))
                            Text(telemetryPillText)
                                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                .tracking(1.1)
                                .foregroundColor(CoachTheme.Palette.energy)
                        }
                    }

                    Text(session.displayName)
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Hero score ring + telemetry metrics
                HStack(spacing: 18) {
                    CoachScoreRing(score: analysisResult.score, size: 108, lineWidth: 9.5)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Text(scoreTier)
                                .font(.system(size: 10.5, weight: .black))
                                .tracking(1.2)
                                .foregroundColor(CoachTheme.Palette.scoreColor(analysisResult.score))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(CoachTheme.Palette.scoreColor(analysisResult.score).opacity(0.16))
                                .overlay(
                                    Capsule()
                                        .stroke(CoachTheme.Palette.scoreColor(analysisResult.score).opacity(0.35), lineWidth: 1)
                                )
                                .clipShape(Capsule())
                        }

                        if let summary, summary.totalUnits > 0 {
                            HStack(spacing: 16) {
                                statColumn(value: "\(summary.totalUnits)", label: unitPluralLabel)
                                Rectangle()
                                    .fill(Color.white.opacity(0.10))
                                    .frame(width: 1, height: 28)
                                statColumn(
                                    value: "\(summary.goodUnits)",
                                    label: "CLEAN",
                                    accent: CoachTheme.Palette.success
                                )
                            }
                        } else {
                            statColumn(
                                value: "\(Int(analysisResult.score.rounded()))%",
                                label: "MECHANICS INDEX",
                                accent: CoachTheme.Palette.scoreColor(analysisResult.score)
                            )
                        }
                    }

                    Spacer(minLength: 0)
                }
                .padding(16)
                .background(carbonSurface.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                // Top coaching takeaway
                if !topFeedback.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(topFeedback.count == 1 ? "TOP TAKEAWAY" : "TOP COACHING CUES")
                            .font(.system(size: 10, weight: .heavy))
                            .tracking(1.3)
                            .foregroundColor(.white.opacity(0.54))

                        ForEach(topFeedback, id: \.id) { item in
                            HStack(alignment: .top, spacing: 9) {
                                Circle()
                                    .fill(item.severity == .critical ? CoachTheme.Palette.danger : CoachTheme.Palette.warning)
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 5)
                                Text(item.message)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.92))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(elevatedSurface.opacity(0.68))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(CoachTheme.Palette.success)
                            .frame(width: 7, height: 7)
                        Text("CLEAN MECHANICS · NO CRITICAL FORM FLAGS")
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.9)
                            .foregroundColor(CoachTheme.Palette.success)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CoachTheme.Palette.success.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(CoachTheme.Palette.success.opacity(0.24), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Divider()
                    .overlay(Color.white.opacity(0.10))

                // Footer attribution
                HStack {
                    Text("ON-DEVICE BIOMECHANICAL ANALYSIS")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(1.1)
                        .foregroundColor(.white.opacity(0.45))
                    Spacer()
                }
            }
            .padding(24)
        }
        .frame(width: 390)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
    }

    private func statColumn(value: String, label: String, accent: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(accent)
            Text(label)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.9)
                .foregroundColor(.white.opacity(0.55))
        }
    }
}

enum SessionSharePayloadBuilder {
    @MainActor
    static func renderCardImage(session: Session, analysisResult: AnalysisResult) -> UIImage? {
        let card = SessionShareCardView(session: session, analysisResult: analysisResult)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        return renderer.uiImage
    }

    @MainActor
    static func shareCaption(for session: Session) -> String {
        if let result = session.analysisResult {
            return "MoveAI \(session.displayName) — Form Score: \(Int(result.score.rounded()))/100"
        }
        return "MoveAI \(session.displayName) session"
    }

    @MainActor
    static func activityItems(session: Session, includeVideo: Bool = false) -> [Any] {
        var items: [Any] = []
        if let result = session.analysisResult,
           let image = renderCardImage(session: session, analysisResult: result) {
            items.append(image)
        }
        items.append(captionItem(for: session))

        if includeVideo, FileManager.default.fileExists(atPath: session.videoURL.path) {
            items.append(session.videoURL)
        }

        return items
    }

    @MainActor
    static func highlightItems(session: Session, exportedURL: URL) -> [Any] {
        [exportedURL, captionItem(for: session)]
    }

    /// The caption, carrying the share sheet header's title and score thumbnail. iOS builds
    /// the header from the caption and shows a generic text icon otherwise. Only one item may
    /// supply a preview: with more, the title becomes "2 Images".
    @MainActor
    private static func captionItem(for session: Session) -> Any {
        let caption = shareCaption(for: session)
        guard let result = session.analysisResult,
              let thumbnail = renderThumbnail(score: result.score) else {
            return caption
        }
        let title = "\(session.displayName) · \(Int(result.score.rounded()))/100"
        return SharePreviewItem(item: caption, title: title, thumbnail: thumbnail)
    }

    /// Square score ring: the full card is unreadable at the share sheet's icon size.
    @MainActor
    static func renderThumbnail(score: Double) -> UIImage? {
        let ring = CoachScoreRing(score: score, size: 88, lineWidth: 9)
            .frame(width: 120, height: 120)
            .background(Color(red: 0.04, green: 0.047, blue: 0.063))
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: ring)
        renderer.scale = 3.0
        return renderer.uiImage
    }
}

/// Items for one presentation. Presenting with `.sheet(item:)` guarantees the sheet is built
/// with its content; a separate flag could open it empty the first time.
struct SharePayload: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// Shares `item` unchanged and supplies the share sheet's header preview.
final class SharePreviewItem: NSObject, UIActivityItemSource {
    let item: Any
    let title: String
    let thumbnail: UIImage

    init(item: Any, title: String, thumbnail: UIImage) {
        self.item = item
        self.title = title
        self.thumbnail = thumbnail
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        item
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        item
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        metadata.iconProvider = NSItemProvider(object: thumbnail)
        metadata.imageProvider = NSItemProvider(object: thumbnail)
        return metadata
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

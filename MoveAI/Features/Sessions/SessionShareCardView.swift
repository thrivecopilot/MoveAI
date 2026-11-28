//
//  SessionShareCardView.swift
//  MoveAI
//
//  Dark-athletic shareable telemetry card (WHOOP / Strava style) rendered via
//  ImageRenderer for 1-tap sharing to iMessage, WhatsApp, X, Instagram, etc.
//

import SwiftUI
import UIKit

struct SessionShareCardView: View {
    let session: Session
    let analysisResult: AnalysisResult

    private var summary: AnalysisSummary? {
        AnalysisSummaryBuilder.buildLegacy(from: analysisResult)
    }

    private var scoreTier: String {
        if analysisResult.score >= 85 { return "ELITE FORM" }
        if analysisResult.score >= 75 { return "SOLID FORM" }
        if analysisResult.score >= 60 { return "BUILDING" }
        return "FOCUS AREA"
    }

    private var topFeedback: [FormFeedback] {
        Array(
            analysisResult.feedback
                .filter { $0.severity == .critical || $0.severity == .warning }
                .prefix(2)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Top bar
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(CoachTheme.Palette.accent)
                        .frame(width: 8, height: 8)
                    Text("MOVEAI")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(2.0)
                        .foregroundColor(.white)
                }

                Spacer()

                Text(session.formattedDate.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.0)
                    .foregroundColor(.white.opacity(0.55))
            }

            // Movement title
            VStack(alignment: .leading, spacing: 4) {
                Text("FORM TELEMETRY")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.4)
                    .foregroundColor(CoachTheme.Palette.accent)

                Text(session.displayName)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(2)
            }

            // Hero score + stats
            HStack(spacing: 20) {
                CoachScoreRing(score: analysisResult.score, size: 104, lineWidth: 9)

                VStack(alignment: .leading, spacing: 8) {
                    Text(scoreTier)
                        .font(.system(size: 11, weight: .black))
                        .tracking(1.2)
                        .foregroundColor(CoachTheme.Palette.scoreColor(analysisResult.score))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(CoachTheme.Palette.scoreColor(analysisResult.score).opacity(0.16))
                        .clipShape(Capsule())

                    if let summary, summary.totalUnits > 0 {
                        HStack(spacing: 14) {
                            statColumn(value: "\(summary.totalUnits)", label: summary.unitKind.summaryTitle.uppercased())
                            statColumn(value: "\(summary.goodUnits)", label: "CLEAN")
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Color(red: 0.082, green: 0.094, blue: 0.122))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Top takeaways
            if !topFeedback.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("TOP COACHING CUES")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(1.2)
                        .foregroundColor(.white.opacity(0.55))

                    ForEach(topFeedback, id: \.id) { item in
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(item.severity == .critical ? CoachTheme.Palette.danger : CoachTheme.Palette.warning)
                                .frame(width: 7, height: 7)
                                .padding(.top, 5)
                            Text(item.message)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.white.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.08))

            HStack {
                Text("ON-DEVICE BIOMECHANICAL ANALYSIS")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.1)
                    .foregroundColor(.white.opacity(0.42))
                Spacer()
                Text("moveai.app")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(CoachTheme.Palette.accent)
            }
        }
        .padding(24)
        .frame(width: 390)
        .background(Color(red: 0.04, green: 0.047, blue: 0.063))
        .preferredColorScheme(.dark)
    }

    private func statColumn(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
            Text(label)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.8)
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
    static func activityItems(session: Session, includeVideo: Bool = false) -> [Any] {
        var items: [Any] = []
        if let result = session.analysisResult {
            if let image = renderCardImage(session: session, analysisResult: result) {
                items.append(image)
            }
            let caption = "MoveAI \(session.displayName) — Form Score: \(Int(result.score.rounded()))/100"
            items.append(caption)
        } else {
            items.append("MoveAI \(session.displayName) session")
        }

        if includeVideo, FileManager.default.fileExists(atPath: session.videoURL.path) {
            items.append(session.videoURL)
        }

        return items
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

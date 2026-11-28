// Requirements: docs/screens/video-review.md

import SwiftUI

struct PlaybackControlsBar: View {
    @ObservedObject var playback: PlaybackController
    let analysisResult: AnalysisResult?
    var issueMarkers: [VideoTimelineView.IssueMarker] = []
    var highlightedFeedbackIds: Set<UUID> = []
    var onMarkerTap: ((VideoTimelineView.IssueMarker) -> Void)?

    private let barBackground = Color(red: 0.045, green: 0.052, blue: 0.070)
    private let accent = CoachTheme.Palette.accent
    private let good = CoachTheme.Palette.success
    private let issue = CoachTheme.Palette.danger
    private let muted = Color.white.opacity(0.68)

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                Button(action: { playback.togglePlayPause() }) {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                        .frame(width: 44, height: 44)
                }
                .disabled(playback.playerStatus != .readyToPlay)
                .accessibilityIdentifier(AccessibilityID.VideoReview.playPauseButton)

                if playback.duration > 0 {
                    let markers = issueMarkers.isEmpty ? TimelineMarkers.from(analysisResult).issueMarkers : issueMarkers
                    VideoTimelineView(
                        duration: playback.duration,
                        currentTime: $playback.currentTime,
                        goodMoments: [],
                        issueMarkers: markers,
                        highlightedFeedbackIds: highlightedFeedbackIds,
                        onSeek: { playback.performSeek(to: $0, precision: .interactive) },
                        onSeekFinished: { playback.performSeek(to: $0, precision: .exact) },
                        style: .ticks,
                        trackColor: muted.opacity(0.35),
                        fillColor: accent.opacity(0.2),
                        thumbColor: .white,
                        thumbStroke: accent,
                        timeColor: muted,
                        goodMarkerColor: good,
                        issueMarkerColor: issue,
                        showTimeLabels: false,
                        onMarkerTap: onMarkerTap
                    )
                    .frame(maxWidth: .infinity)
                }

            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity)
        .background(barBackground.ignoresSafeArea(.container, edges: .bottom))
        .accessibilityIdentifier("VideoReview.PlaybackBar")
        .accessibilityElement(children: .contain)
    }
}

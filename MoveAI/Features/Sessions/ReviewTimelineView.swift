import SwiftUI

/// The timeline drawn as the movement itself: hip height, or reach for strikes.
/// Yellow dots are the moments with the fault.
struct ReviewTimelineView: View {
    let playback: PlaybackController
    let currentTime: Double
    let duration: Double
    /// Values from 0 to 1. Empty draws a flat line.
    let wave: [Double]
    let faultTimes: [Double]
    let onTapFault: (Int) -> Void

    @State private var wasPlaying: Bool?

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            Canvas { context, _ in
                draw(in: context, size: size)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard abs(value.translation.width) > 4 || wasPlaying != nil else { return }
                        if wasPlaying == nil {
                            wasPlaying = playback.isPlaying
                            playback.pause()
                        }
                        playback.performSeek(to: time(at: value.location.x, in: size), precision: .interactive)
                    }
                    .onEnded { value in
                        let isTap = wasPlaying == nil
                        if isTap, let fault = nearestFault(to: value.location.x, in: size) {
                            CoachHaptics.selection()
                            onTapFault(fault)
                            return
                        }
                        playback.performSeek(to: time(at: value.location.x, in: size))
                        if wasPlaying == true { playback.play() }
                        wasPlaying = nil
                    }
            )
        }
        .frame(height: 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timeline")
        .accessibilityValue("\(ReviewTimeline.clock(currentTime)) of \(ReviewTimeline.clock(duration))")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1.0 : -1.0
            playback.performSeek(to: currentTime + step)
        }
        .accessibilityIdentifier(AccessibilityID.VideoReview.timeline)
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let values = wave.count > 1 ? wave : [0.5, 0.5]
        let points = values.enumerated().map { index, value in
            CGPoint(
                x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                y: 10 + (size.height - 20) * (1 - CGFloat(value))
            )
        }
        var line = Path()
        line.addLines(points)
        let style = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
        context.stroke(line, with: .color(.white.opacity(0.4)), style: style)

        let playhead = position(of: currentTime, in: size)
        var played = context
        played.clip(to: Path(CGRect(x: -4, y: 0, width: playhead + 4, height: size.height)))
        played.stroke(line, with: .color(.white), style: style)

        for time in faultTimes {
            let x = position(of: time, in: size)
            let dot = CGRect(x: x - 6, y: height(at: x, on: points) - 6, width: 12, height: 12)
            context.fill(Path(ellipseIn: dot), with: .color(CoachTheme.Palette.fixOnVideo))
        }

        let bar = CGRect(x: playhead - 1.5, y: 0, width: 3, height: size.height)
        context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(.white))
    }

    private func height(at x: CGFloat, on points: [CGPoint]) -> CGFloat {
        guard let after = points.firstIndex(where: { $0.x >= x }) else { return points.last?.y ?? 0 }
        guard after > 0 else { return points[0].y }
        let (a, b) = (points[after - 1], points[after])
        return a.y + (b.y - a.y) * (x - a.x) / max(b.x - a.x, 0.001)
    }

    private func position(of time: Double, in size: CGSize) -> CGFloat {
        guard duration > 0 else { return 0 }
        return size.width * CGFloat(min(1, max(0, time / duration)))
    }

    private func time(at x: CGFloat, in size: CGSize) -> Double {
        duration * Double(min(1, max(0, x / max(size.width, 1))))
    }

    private func nearestFault(to x: CGFloat, in size: CGSize) -> Int? {
        faultTimes.indices
            .map { (index: $0, distance: abs(position(of: faultTimes[$0], in: size) - x)) }
            .filter { $0.distance <= 22 }
            .min { $0.distance < $1.distance }?
            .index
    }
}

#Preview {
    ReviewTimelineView(
        playback: PlaybackController(videoURL: URL(fileURLWithPath: "/path/to/video.mp4")),
        currentTime: 4,
        duration: 10,
        wave: (0..<80).map { 0.5 + 0.5 * cos(Double($0) / 6) },
        faultTimes: [2.4, 7.1],
        onTapFault: { _ in }
    )
    .padding()
    .background(.black)
}

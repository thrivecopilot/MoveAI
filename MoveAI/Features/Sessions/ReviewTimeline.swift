import Foundation

/// Rep and fault times as positions in the video.
struct ReviewTimeline {
    struct Rep: Equatable {
        let number: Int
        let start: Double
        let end: Double
    }

    /// Seconds from the start of the video to the first pose. Fault times count from that pose.
    let offset: Double
    let reps: [Rep]

    init(result: AnalysisResult?, firstPose: Date?, offset: Double) {
        self.offset = offset
        let reps = result?.reps ?? []
        // Rep times are clock times of the poses. Without poses, the first rep has to do as the start.
        let isClockTime = (reps.first?.startTime ?? 0) > 1_000_000
        let origin = isClockTime
            ? firstPose?.timeIntervalSince1970 ?? reps.map(\.startTime).min() ?? 0
            : 0
        self.reps = reps
            .map { Rep(number: $0.repNumber, start: $0.startTime - origin + offset, end: $0.endTime - origin + offset) }
            .filter { $0.end > $0.start }
            .sorted { $0.start < $1.start }
    }

    func time(of moment: FormFeedback) -> Double {
        max(0, moment.timestamp + offset)
    }

    /// The rep on screen. Between two reps this is the one that just ended.
    func rep(at time: Double) -> Rep? {
        reps.last { $0.start <= time } ?? reps.first
    }

    /// The part of the video to play for a fault: its rep, or the seconds around it.
    func span(around moment: FormFeedback) -> (start: Double, end: Double) {
        let time = time(of: moment)
        if let rep = reps.first(where: { $0.start <= time && time <= $0.end }) {
            return (rep.start, rep.end)
        }
        return (max(0, time - 1.5), time + 1)
    }

    static func clock(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

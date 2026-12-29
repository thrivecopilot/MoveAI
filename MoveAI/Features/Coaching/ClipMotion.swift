import CoreGraphics
import Foundation

/// How the body moves through a clip: the line behind the timeline, and the moment worth showing.
enum ClipMotion {
    /// Tall enough that heights and reaches compare like they do in a phone video.
    private static let picture = CGSize(width: 9, height: 16)

    /// The movement as values from 0 to 1, where 1 is standing tall or reaching furthest.
    /// Empty when the body was not seen for long enough.
    static func wave(
        track: PoseTrack,
        movement: MovementType,
        isRecordedLive: Bool,
        duration: Double,
        count: Int = 80
    ) -> [Double] {
        guard duration > 0, count > 1 else { return [] }
        let projection = PoseProjection(size: picture, isRecordedLive: isRecordedLive)
        let raw = (0..<count).map { index -> Double? in
            track.pose(at: duration * (Double(index) + 0.5) / Double(count))
                .flatMap { value(of: $0, movement: movement, projection: projection) }
        }
        let known = raw.compactMap { $0 }
        guard known.count >= count / 4, let low = known.min(), let high = known.max(), high > low else { return [] }

        var last = known[0]
        return raw.map { value in
            last = value ?? last
            return (last - low) / (high - low)
        }
    }

    /// The bottom of the squat or the longest reach. The middle of a run.
    static func keyMoment(track: PoseTrack, movement: MovementType, isRecordedLive: Bool) -> Double? {
        let times = track.sampleTimes
        guard !times.isEmpty else { return nil }
        guard movement != .running else { return times[times.count / 2] }
        let projection = PoseProjection(size: picture, isRecordedLive: isRecordedLive)
        let values = times.compactMap { time in
            track.pose(at: time)
                .flatMap { value(of: $0, movement: movement, projection: projection) }
                .map { (time: time, value: $0) }
        }
        return movement == .muayThai
            ? values.max { $0.value < $1.value }?.time
            : values.min { $0.value < $1.value }?.time
    }

    private static func value(
        of pose: PoseDetectionResult,
        movement: MovementType,
        projection: PoseProjection
    ) -> Double? {
        if movement == .muayThai {
            // Whichever limb is furthest from the hips: a punch or a kick.
            guard let hip = middle(pose.point(.leftHip, in: projection), pose.point(.rightHip, in: projection)) else {
                return nil
            }
            return [BodyJoint.leftWrist, .rightWrist, .leftAnkle, .rightAnkle]
                .compactMap { pose.point($0, in: projection) }
                .map { Double(abs($0.x - hip.x)) }
                .max()
        }
        return middle(pose.point(.leftHip, in: projection), pose.point(.rightHip, in: projection))
            .map { Double(-$0.y) }
    }

    private static func middle(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
        guard let a, let b else { return a ?? b }
        return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

/// Where to put a picture so that the body in it is large and in view.
enum ClipFraming {
    /// - Parameters:
    ///   - body: The body in the picture, in fractions of its width and height.
    ///   - bodyHeight: How much of the container's height the body should take up.
    ///   - centerY: Where the middle of the body should sit, from 0 at the top to 1.
    /// - Returns: The picture's frame inside the container. It always covers the container.
    static func frame(
        picture: CGSize,
        body: CGRect?,
        container: CGSize,
        bodyHeight: CGFloat = 0.72,
        centerY: CGFloat = 0.5
    ) -> CGRect {
        guard picture.width > 0, picture.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let fill = max(container.width / picture.width, container.height / picture.height)
        var scale = fill
        if let body, body.height > 0 {
            // A body bent forward is wide, so it may have to be shorter than asked to stay in view.
            let widest = body.width > 0 ? container.width * 0.86 / (body.width * picture.width) : .infinity
            let wanted = min(container.height * bodyHeight / (body.height * picture.height), widest)
            // Zooming in further than this shows more blur than body.
            scale = min(max(fill, wanted), fill * 1.8)
        }
        let size = CGSize(width: picture.width * scale, height: picture.height * scale)
        let focus = body.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.5)
        let x = container.width / 2 - focus.x * size.width
        let y = container.height * centerY - focus.y * size.height
        return CGRect(
            x: min(0, max(container.width - size.width, x)),
            y: min(0, max(container.height - size.height, y)),
            width: size.width,
            height: size.height
        )
    }
}

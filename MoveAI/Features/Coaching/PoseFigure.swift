import SwiftUI

/// Maps stored pose coordinates onto a picture of the given size.
///
/// Vision counts up from the bottom. Recordings scored by older versions of the app also store the
/// pose turned by 90 degrees.
struct PoseProjection {
    let size: CGSize
    let isRecordedLive: Bool
    /// The front camera's live preview is a mirror image. Recordings never are.
    var isMirrored = false

    func point(_ position: CGPoint) -> CGPoint {
        let point = isRecordedLive
            ? CGPoint(x: position.y * size.width, y: position.x * size.height)
            : CGPoint(x: position.x * size.width, y: (1 - position.y) * size.height)
        return isMirrored ? CGPoint(x: size.width - point.x, y: point.y) : point
    }
}

extension [PoseDetectionResult] {
    /// Poses stored by an older version of the app, as the analyzers expect them: upright, timed from
    /// the first pose, and numbered at 30 per second. They were stored with the time of day, and
    /// numbered one by one although frames had been skipped.
    var olderRecordingForScoring: [PoseDetectionResult] {
        let times = PoseTrack(poses: self, isRecordedLive: true, duration: 0).sampleTimes
        var last = -1
        return zip(self, times).map { pose, time in
            last = Swift.max(last + 1, Int((time * PoseTrack.importedSampleRate).rounded()))
            return PoseDetectionResult(keypoints: pose.turnedUpright.keypoints, frameIndex: last, timestamp: Date(timeIntervalSince1970: time))
        }
    }
}

extension PoseDetectionResult {
    /// The same pose upright, for one that an older version of the app stored sideways.
    var turnedUpright: PoseDetectionResult {
        PoseDetectionResult(
            keypoints: keypoints.map {
                PoseKeypoint(
                    name: $0.name,
                    position: CGPoint(x: $0.position.y, y: 1 - $0.position.x),
                    confidence: $0.confidence
                )
            },
            frameIndex: frameIndex,
            timestamp: timestamp
        )
    }

    /// Position of a joint on the picture, or nil when it was not seen clearly.
    func point(_ joint: BodyJoint, in projection: PoseProjection) -> CGPoint? {
        guard let keypoint = keypoints.first(where: { $0.name == joint.rawValue }),
              keypoint.confidence > 0.3 else { return nil }
        return projection.point(keypoint.position)
    }

    /// The smallest rectangle around every joint that was seen clearly.
    func bounds(in projection: PoseProjection) -> CGRect? {
        let points = keypoints.filter { $0.confidence > 0.3 }.map { projection.point($0.position) }
        guard points.count >= 4,
              let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

extension BodySide {
    /// The side facing the camera, or nil for a front or back view.
    ///
    /// Decided once for a whole clip so that the drawing does not flicker between sides.
    /// - Parameter aspectRatio: Displayed width / height of the video, or nil when it can't be read.
    static func facingCamera(
        in poses: [PoseDetectionResult],
        isRecordedLive: Bool,
        aspectRatio: Double?
    ) -> BodySide? {
        let projection = PoseProjection(
            size: CGSize(width: 1000 * (aspectRatio ?? 9 / 16), height: 1000),
            isRecordedLive: isRecordedLive
        )
        let step = max(1, poses.count / 40)
        let samples = stride(from: 0, to: poses.count, by: step).map { poses[$0] }

        var spreads: [CGFloat] = []
        for pose in samples {
            guard let leftShoulder = pose.point(.leftShoulder, in: projection),
                  let rightShoulder = pose.point(.rightShoulder, in: projection),
                  let leftHip = pose.point(.leftHip, in: projection),
                  let rightHip = pose.point(.rightHip, in: projection) else { continue }
            let torso = hypot(
                (leftShoulder.x + rightShoulder.x - leftHip.x - rightHip.x) / 2,
                (leftShoulder.y + rightShoulder.y - leftHip.y - rightHip.y) / 2
            )
            guard torso > 1 else { continue }
            spreads.append((abs(leftShoulder.x - rightShoulder.x) + abs(leftHip.x - rightHip.x)) / 2 / torso)
        }

        func confidence(_ joints: [BodyJoint]) -> Float {
            let names = Set(joints.map(\.rawValue))
            return samples.reduce(0) { total, pose in
                total + pose.keypoints.filter { names.contains($0.name) }.reduce(0) { $0 + $1.confidence }
            }
        }
        let left = confidence([.leftShoulder, .leftHip, .leftKnee, .leftAnkle])
        let right = confidence([.rightShoulder, .rightHip, .rightKnee, .rightAnkle])

        // With one side hidden there is nothing to measure, so only confidence tells.
        if spreads.isEmpty {
            return left == right ? nil : (left > right ? .left : .right)
        }
        guard spreads.sorted()[spreads.count / 2] < 0.35 else { return nil }
        return left >= right ? .left : .right
    }
}

/// One line of the drawn body, such as an arm. The screen and the exported clip both draw these.
struct PoseLimb {
    /// Radius of a joint's dot, in line widths.
    static let dotScale: CGFloat = 1.1

    let path: Path
    /// The joints to mark. Empty on the far side.
    let dots: [CGPoint]
    let isNear: Bool

    var opacity: Double { isNear ? 0.95 : 0.35 }
    var widthScale: CGFloat { isNear ? 1 : 0.5 }

    private static let chains: [(left: [BodyJoint], right: [BodyJoint])] = [
        ([.leftShoulder, .leftElbow, .leftWrist], [.rightShoulder, .rightElbow, .rightWrist]),
        ([.leftShoulder, .leftHip, .leftKnee, .leftAnkle, .leftFootIndex],
         [.rightShoulder, .rightHip, .rightKnee, .rightAnkle, .rightFootIndex]),
        ([.leftEar, .leftShoulder], [.rightEar, .rightShoulder]),
    ]

    /// The far side first, so the near side is drawn over it.
    /// A front view, without a near side, shows both sides alike.
    static func all(of pose: PoseDetectionResult, nearSide: BodySide?, in projection: PoseProjection) -> [PoseLimb] {
        func limb(_ joints: [BodyJoint], isNear: Bool) -> PoseLimb {
            let points = joints.map { pose.point($0, in: projection) }
            var path = Path()
            for (start, end) in zip(points, points.dropFirst()) {
                guard let start, let end else { continue }
                path.move(to: start)
                path.addLine(to: end)
            }
            return PoseLimb(path: path, dots: isNear ? points.compactMap { $0 } : [], isNear: isNear)
        }
        func side(_ side: BodySide, isNear: Bool) -> [PoseLimb] {
            chains.map { limb(side == .left ? $0.left : $0.right, isNear: isNear) }
        }
        guard let nearSide else {
            return side(.left, isNear: true) + side(.right, isNear: true)
                + [limb([.leftShoulder, .rightShoulder], isNear: true), limb([.leftHip, .rightHip], isNear: true)]
        }
        return side(nearSide == .left ? .right : .left, isNear: false) + side(nearSide, isNear: true)
    }
}

/// The body drawn over a video or a still.
///
/// White for the side facing the camera, faint for the far side, yellow only on what to fix.
struct PoseFigure: View {
    let pose: PoseDetectionResult?
    let projection: PoseProjection
    let nearSide: BodySide?
    var mark: FaultMark?
    var lineWidth: CGFloat = 4

    var body: some View {
        Canvas { context, size in
            guard let pose else { return }
            let limbs = PoseLimb.all(of: pose, nearSide: nearSide, in: projection)
            limbs.filter { !$0.isNear }.forEach { draw($0, in: context) }
            if let level = mark?.level.flatMap({ pose.point($0, in: projection) }) {
                var line = Path()
                line.move(to: CGPoint(x: 0, y: level.y))
                line.addLine(to: CGPoint(x: size.width, y: level.y))
                context.stroke(
                    line,
                    with: .color(CoachTheme.Palette.fixOnVideo),
                    style: StrokeStyle(lineWidth: lineWidth * 0.6, lineCap: .round, dash: [1, lineWidth * 2])
                )
            }
            limbs.filter(\.isNear).forEach { draw($0, in: context) }
            for joint in mark?.joints ?? [] {
                guard let point = pose.point(joint, in: projection) else { continue }
                fillDot(at: point, radius: lineWidth * 1.9, color: CoachTheme.Palette.fixOnVideo, in: context)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ limb: PoseLimb, in context: GraphicsContext) {
        context.stroke(
            limb.path,
            with: .color(.white.opacity(limb.opacity)),
            style: StrokeStyle(lineWidth: lineWidth * limb.widthScale, lineCap: .round, lineJoin: .round)
        )
        for point in limb.dots {
            fillDot(at: point, radius: lineWidth * PoseLimb.dotScale, color: .white, in: context)
        }
    }

    private func fillDot(at point: CGPoint, radius: CGFloat, color: Color, in context: GraphicsContext) {
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        context.fill(Path(ellipseIn: rect), with: .color(color))
    }
}

#Preview {
    PoseFigure(
        pose: PoseDetectionResult(
            keypoints: [
                PoseKeypoint(name: "leftShoulder", position: CGPoint(x: 0.45, y: 0.7), confidence: 0.9),
                PoseKeypoint(name: "leftHip", position: CGPoint(x: 0.35, y: 0.45), confidence: 0.9),
                PoseKeypoint(name: "leftKnee", position: CGPoint(x: 0.6, y: 0.4), confidence: 0.9),
                PoseKeypoint(name: "leftAnkle", position: CGPoint(x: 0.5, y: 0.2), confidence: 0.9),
            ],
            frameIndex: 0
        ),
        projection: PoseProjection(size: CGSize(width: 300, height: 500), isRecordedLive: false),
        nearSide: .left,
        mark: FaultMark(joints: [.leftHip], level: .leftKnee)
    )
    .frame(width: 300, height: 500)
    .background(.black)
}

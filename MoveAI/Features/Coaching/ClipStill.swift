import AVFoundation
import SwiftUI

/// One frame of a clip with the body drawn on it.
struct ClipStillPicture {
    let image: UIImage
    let pose: PoseDetectionResult?
    let nearSide: BodySide?
    let mark: FaultMark?
    let isRecordedLive: Bool
}

@MainActor
enum ClipStillLoader {
    private final class Box { let picture: ClipStillPicture; init(_ picture: ClipStillPicture) { self.picture = picture } }
    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        // About 25 stills. Enough for the clips on screen and a few around them.
        cache.totalCostLimit = 120_000_000
        return cache
    }()

    /// The frame where the clip's main fault shows, or its key moment when there is none.
    static func picture(for session: Session, from sessionManager: SessionManager) async -> ClipStillPicture? {
        // A second analysis changes the fault, so it is part of the key.
        let analyzed = session.analysisResult?.timestamp.timeIntervalSince1970 ?? 0
        let key = "\(session.id.uuidString).\(analyzed).\(session.isRecordedLive)" as NSString
        if let cached = cache.object(forKey: key) { return cached.picture }

        guard FileManager.default.fileExists(atPath: session.videoURL.path) else { return nil }
        let asset = AVURLAsset(url: session.videoURL)
        guard let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0 else { return nil }

        let poses = await sessionManager.loadPoseData(for: session)
        let isRecordedLive = session.isRecordedLive
        let movement = session.movementType
        let moment = session.analysisResult.flatMap { FormFault.all(in: $0).first?.worst }

        let plan = await Task.detached(priority: .userInitiated) {
            () -> (track: PoseTrack, time: Double, nearSide: BodySide?) in
            let track = PoseTrack(poses: poses, isRecordedLive: isRecordedLive, duration: length)
            // Fault times count from the first pose, which is not the first frame of a recording.
            let time = moment.map { $0.timestamp + (track.sampleTimes.first ?? 0) }
                ?? ClipMotion.keyMoment(track: track, movement: movement, isRecordedLive: isRecordedLive)
                ?? length / 2
            let aspectRatio = await VideoProcessingHelpers.displayAspectRatio(of: asset)
            return (track, time, BodySide.facingCamera(in: poses, isRecordedLive: isRecordedLive, aspectRatio: aspectRatio))
        }.value

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1400, height: 1400)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let wanted = CMTime(seconds: min(max(0, plan.time), max(0, length - 0.05)), preferredTimescale: 600)
        guard let frame = try? await generator.image(at: wanted) else { return nil }

        let picture = ClipStillPicture(
            image: UIImage(cgImage: frame.image),
            pose: plan.track.pose(at: frame.actualTime.seconds),
            nearSide: plan.nearSide,
            mark: moment.map { FaultMark(moment: $0, nearSide: plan.nearSide) },
            isRecordedLive: isRecordedLive
        )
        cache.setObject(Box(picture), forKey: key, cost: frame.image.bytesPerRow * frame.image.height)
        return picture
    }
}

/// A still from a session, framed around the body. Shows a plain tile until it is ready.
struct ClipStillView: View {
    let session: Session
    let sessionManager: SessionManager
    var bodyHeight: CGFloat = 0.72
    var centerY: CGFloat = 0.5
    var lineWidth: CGFloat = 4

    @State private var picture: ClipStillPicture?

    private struct LoadKey: Hashable {
        let id: UUID
        let analyzed: Date?
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                CoachTheme.Palette.tile
                if let picture {
                    let frame = framing(of: picture, in: geometry.size)
                    Image(uiImage: picture.image)
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .overlay {
                            PoseFigure(
                                pose: picture.pose,
                                projection: PoseProjection(size: frame.size, isRecordedLive: picture.isRecordedLive),
                                nearSide: picture.nearSide,
                                mark: picture.mark,
                                lineWidth: lineWidth
                            )
                        }
                        .offset(x: frame.minX, y: frame.minY)
                        .transition(.opacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
        .accessibilityHidden(true)
        .task(id: LoadKey(id: session.id, analyzed: session.analysisResult?.timestamp)) {
            let loaded = await ClipStillLoader.picture(for: session, from: sessionManager)
            guard !Task.isCancelled else { return }
            withAnimation(CoachTheme.Motion.standard) { picture = loaded }
        }
    }

    private func framing(of picture: ClipStillPicture, in container: CGSize) -> CGRect {
        let whole = PoseProjection(size: CGSize(width: 1, height: 1), isRecordedLive: picture.isRecordedLive)
        return ClipFraming.frame(
            picture: picture.image.size,
            body: picture.pose?.bounds(in: whole),
            container: container,
            bodyHeight: bodyHeight,
            centerY: centerY
        )
    }
}

#if DEBUG
#Preview {
    ClipStillView(session: PreviewData.sessionWithAnalysis(), sessionManager: SessionManager())
        .frame(width: 350, height: 500)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
}
#endif

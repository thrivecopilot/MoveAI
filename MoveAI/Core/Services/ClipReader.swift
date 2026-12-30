import Foundation

/// Reads the body from a clip filmed with the camera, the same way an imported video is read.
///
/// The body lines drawn while filming skip frames and are only a guide. A score needs every
/// frame, so it comes from the saved video.
@MainActor
final class ClipReader: ObservableObject {
    static let shared = ClipReader()

    typealias Read = @MainActor (Session, @escaping (Double) -> Void) async throws -> [PoseDetectionResult]

    /// How far each clip being read has got, in steps of 5 percent.
    @Published private(set) var percent: [UUID: Int] = [:]

    private var running: [UUID: Task<Void, Error>] = [:]
    private let read: Read

    init(read: @escaping Read = ClipReader.readVideo) {
        self.read = read
    }

    struct Selection {
        let technique: MuayThaiTechnique?
        let stance: FightStance?
    }

    /// A completed empty read is not the same as a missing/corrupt sidecar. Recover the
    /// latter from the video regardless of how it was captured or whether it was scored.
    ///
    /// Frames without a single body point were saved before a completed empty read was an empty
    /// list, and may come from a read where body tracking failed. Those are read once more.
    func posesForReview(_ session: Session, in manager: SessionManager) async throws -> [PoseDetectionResult] {
        if let stored = await manager.storedPoses(for: session), stored.isEmpty || !stored.showNobody { return stored }
        try await readAndSave(session, in: manager)
        guard let saved = manager.sessions.first(where: { $0.id == session.id }),
              let poses = await manager.storedPoses(for: saved) else { throw CancellationError() }
        return poses
    }

    /// Commit a choice and its result together, only after analysis succeeds. Read the
    /// latest session after awaiting analysis so edits to notes aren't overwritten.
    func scoreForReview(_ session: Session, poses: [PoseDetectionResult], changingTo change: Selection?,
                        in manager: SessionManager, using service: AnalysisServiceProtocol) async throws {
        guard let saved = manager.sessions.first(where: { $0.id == session.id }) else { return }
        guard saved.analysisResult == nil || change != nil else { return }
        guard !poses.isEmpty else { throw AnalysisError.noPoseData }
        let choice = change ?? Selection(technique: saved.technique, stance: saved.fightStance)
        let result = try await service.analyzeMovement(MovementRecording(
            movementType: saved.movementType, technique: choice.technique, fightStance: choice.stance,
            videoURL: saved.videoURL, duration: 0,
            poseData: saved.isRecordedLive ? poses.olderRecordingForScoring : poses
        ))
        guard let latest = manager.sessions.first(where: { $0.id == saved.id }),
              latest.technique == saved.technique, latest.fightStance == saved.fightStance,
              latest.analysisResult?.timestamp == saved.analysisResult?.timestamp else { return }
        manager.updateSession(Session(
            id: latest.id, movementType: latest.movementType, technique: choice.technique,
            fightStance: choice.stance, videoURL: latest.videoURL, timestamp: latest.timestamp,
            analysisResult: result, poseData: latest.poseData, notes: latest.notes,
            isRecordedLive: latest.isRecordedLive
        ))
    }

    /// Reads the clip and saves its poses. A second call for the same clip waits for the first,
    /// and leaving the screen does not stop it.
    func readAndSave(_ session: Session, in sessionManager: SessionManager) async throws {
        let id = session.id
        if let task = running[id] { return try await task.value }

        let task = Task {
            defer {
                running[id] = nil
                percent[id] = nil
            }
            percent[id] = 0
            let poses = try await read(session) { progress in
                let step = Int(progress * 20) * 5
                if self.percent[id] != step { self.percent[id] = step }
            }
            // Notes may have changed meanwhile, so start from the saved copy.
            guard let saved = sessionManager.sessions.first(where: { $0.id == id }) else { return }
            sessionManager.updateSession(saved.read(as: poses.showNobody ? [] : poses))
        }
        running[id] = task
        try await task.value
    }

    private static func readVideo(_ session: Session, progress: @escaping (Double) -> Void) async throws -> [PoseDetectionResult] {
        let recording = try await VideoProcessor().processVideo(
            session.videoURL,
            movementType: session.movementType,
            technique: session.technique,
            fightStance: session.fightStance,
            progressHandler: progress
        )
        return recording.poseData ?? []
    }
}

private extension Session {
    /// The same clip with poses read from its video, which are upright and evenly timed.
    func read(as poses: [PoseDetectionResult]) -> Session {
        Session(
            id: id,
            movementType: movementType,
            technique: technique,
            fightStance: fightStance,
            videoURL: videoURL,
            timestamp: timestamp,
            analysisResult: analysisResult,
            poseData: poses,
            notes: notes,
            isRecordedLive: false
        )
    }
}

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

    /// True for a recording that has no poses yet. Older versions of the app stored the poses seen
    /// while filming. Those recordings keep them, and are never read again.
    static func needsReading(_ session: Session, poses: [PoseDetectionResult]) -> Bool {
        session.isRecordedLive && session.analysisResult == nil && poses.isEmpty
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
            sessionManager.updateSession(saved.read(as: poses))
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

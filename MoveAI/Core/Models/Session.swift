//
//  Session.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation

struct Session: Identifiable, Codable {
    let id: UUID
    let movementType: MovementType
    let technique: MuayThaiTechnique?
    let fightStance: FightStance?
    let videoURL: URL
    let timestamp: Date
    let analysisResult: AnalysisResult?
    let poseData: [PoseDetectionResult]?
    let notes: String?
    /// True for a recording with poses from an older version of the app, which are stored sideways,
    /// and for a new recording until `ClipReader` has read its video. False means upright poses.
    let isRecordedLive: Bool
    
    init(
        id: UUID = UUID(),
        movementType: MovementType,
        technique: MuayThaiTechnique? = nil,
        fightStance: FightStance? = nil,
        videoURL: URL,
        timestamp: Date = Date(),
        analysisResult: AnalysisResult? = nil,
        poseData: [PoseDetectionResult]? = nil,
        notes: String? = nil,
        isRecordedLive: Bool = false  // Default to false for backward compatibility
    ) {
        self.id = id
        self.movementType = movementType
        self.technique = technique
        self.fightStance = fightStance
        self.videoURL = videoURL
        self.timestamp = timestamp
        self.analysisResult = analysisResult
        self.poseData = poseData
        self.notes = notes
        self.isRecordedLive = isRecordedLive
    }
    
    var displayName: String {
        if movementType == .muayThai {
            if let technique {
                return "\(movementType.displayName) - \(technique.displayName)"
            }

            if let detected = analysisResult?.detectedStrikeName {
                return "\(movementType.displayName) - \(detected)"
            }
        }
        return movementType.displayName
    }
    
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: timestamp)
    }
    
    var score: Double? {
        return analysisResult?.reliableScore
    }
    
    var hasAnalysis: Bool {
        return analysisResult != nil
    }
}

// MARK: - Codable (video path portability)
//
// The app container path changes on every app update and device restore, so
// sessions must not persist absolute video URLs. Videos the app owns are
// stored by file name and resolved against the current container on decode.
// Non-owned URLs (bundle fixtures, previews) are stored as-is.
extension Session {
    private enum CodingKeys: String, CodingKey {
        case id, movementType, technique, fightStance, timestamp
        case analysisResult, poseData, notes, isRecordedLive
        case videoFileName
        case videoURL // legacy: absolute URL written by older builds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.movementType = try container.decode(MovementType.self, forKey: .movementType)
        self.technique = try container.decodeIfPresent(MuayThaiTechnique.self, forKey: .technique)
        self.fightStance = try container.decodeIfPresent(FightStance.self, forKey: .fightStance)
        self.timestamp = try container.decode(Date.self, forKey: .timestamp)
        self.analysisResult = try container.decodeIfPresent(AnalysisResult.self, forKey: .analysisResult)
        self.poseData = try container.decodeIfPresent([PoseDetectionResult].self, forKey: .poseData)
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes)
        self.isRecordedLive = try container.decodeIfPresent(Bool.self, forKey: .isRecordedLive) ?? false
        self.videoURL = try Self.decodeVideoURL(from: container)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(movementType, forKey: .movementType)
        try container.encodeIfPresent(technique, forKey: .technique)
        try container.encodeIfPresent(fightStance, forKey: .fightStance)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encodeIfPresent(analysisResult, forKey: .analysisResult)
        try container.encodeIfPresent(poseData, forKey: .poseData)
        try container.encodeIfPresent(notes, forKey: .notes)
        try container.encode(isRecordedLive, forKey: .isRecordedLive)
        if VideoStorage.isOwned(videoURL) {
            try container.encode(videoURL.lastPathComponent, forKey: .videoFileName)
        } else {
            try container.encode(videoURL, forKey: .videoURL)
        }
    }

    private static func decodeVideoURL(from container: KeyedDecodingContainer<CodingKeys>) throws -> URL {
        if let fileName = try container.decodeIfPresent(String.self, forKey: .videoFileName) {
            return VideoStorage.videoURL(forFileName: fileName)
        }
        let legacyURL = try container.decode(URL.self, forKey: .videoURL)
        return VideoStorage.resolveStoredURL(legacyURL)
    }
}

// MARK: - Session Metadata (for index file)

struct SessionMetadata: Codable {
    let id: UUID
    let movementType: MovementType
    let technique: MuayThaiTechnique?
    let fightStance: FightStance?
    let timestamp: Date
    let videoURL: URL
    let hasAnalysis: Bool
    let score: Double?

    init(from session: Session) {
        self.id = session.id
        self.movementType = session.movementType
        self.technique = session.technique
        self.fightStance = session.fightStance
        self.timestamp = session.timestamp
        self.videoURL = session.videoURL
        self.hasAnalysis = session.hasAnalysis
        self.score = session.score
    }

    // Same video-path portability rules as Session (see extension below).
    private enum CodingKeys: String, CodingKey {
        case id, movementType, technique, fightStance, timestamp, hasAnalysis, score
        case videoFileName
        case videoURL // legacy: absolute URL written by older builds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.movementType = try container.decode(MovementType.self, forKey: .movementType)
        self.technique = try container.decodeIfPresent(MuayThaiTechnique.self, forKey: .technique)
        self.fightStance = try container.decodeIfPresent(FightStance.self, forKey: .fightStance)
        self.timestamp = try container.decode(Date.self, forKey: .timestamp)
        self.hasAnalysis = try container.decode(Bool.self, forKey: .hasAnalysis)
        self.score = try container.decodeIfPresent(Double.self, forKey: .score)
        if let fileName = try container.decodeIfPresent(String.self, forKey: .videoFileName) {
            self.videoURL = VideoStorage.videoURL(forFileName: fileName)
        } else {
            self.videoURL = VideoStorage.resolveStoredURL(try container.decode(URL.self, forKey: .videoURL))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(movementType, forKey: .movementType)
        try container.encodeIfPresent(technique, forKey: .technique)
        try container.encodeIfPresent(fightStance, forKey: .fightStance)
        try container.encode(timestamp, forKey: .timestamp)
        try container.encode(hasAnalysis, forKey: .hasAnalysis)
        try container.encodeIfPresent(score, forKey: .score)
        if VideoStorage.isOwned(videoURL) {
            try container.encode(videoURL.lastPathComponent, forKey: .videoFileName)
        } else {
            try container.encode(videoURL, forKey: .videoURL)
        }
    }
}

// MARK: - Session Manager

@MainActor
class SessionManager: ObservableObject {
    @Published var sessions: [Session] = [] {
        didSet {
            guard !pendingSaveIDs.isEmpty else { return }
            let live = Set(sessions.map(\.id))
            if let visibleSaveErrorID, !live.contains(visibleSaveErrorID) { lastStorageError = nil }
            if pendingSaveIDs.contains(where: { !live.contains($0) }) {
                pendingSaveIDs.removeAll { !live.contains($0) }
            }
        }
    }
    /// User-visible description of the most recent storage failure. Saves and
    /// deletes previously failed silently; the active screen presents this until acknowledged.
    @Published var lastStorageError: String? {
        didSet { visibleSaveErrorID = nil }
    }
    // Only failed interactive writes are retryable. No clip contents are duplicated
    // or persisted here. Look up the latest live session when retry actually runs.
    @Published private var pendingSaveIDs: [UUID] = []
    private var visibleSaveErrorID: UUID?

    var nextPendingSave: Session? {
        guard let id = pendingSaveIDs.first else { return nil }
        return sessions.first { $0.id == id }
    }

    func retrySave(for id: UUID) {
        guard pendingSaveIDs.contains(id), let session = sessions.first(where: { $0.id == id }) else { return }
        persistInteractiveSave(session)
        updateSessionsIndex()
    }

    private func persistInteractiveSave(_ session: Session) {
        if saveSession(session) {
            if pendingSaveIDs.contains(session.id) { pendingSaveIDs.removeAll { $0 == session.id } }
            if visibleSaveErrorID == session.id { lastStorageError = nil }
        } else {
            if !pendingSaveIDs.contains(session.id) { pendingSaveIDs.append(session.id) }
            visibleSaveErrorID = session.id
        }
    }

    func acknowledgeStorageError(_ message: String) {
        // A stale dismiss action must not clear a newer failure.
        if lastStorageError == message { lastStorageError = nil }
    }

    private let userDefaults: UserDefaults
    private let sessionsKey = "saved_sessions"
    private let migrationKey = "sessions_migrated_to_files"

    /// Pose sidecars hydrated on demand, keyed by session id. Intentionally not
    /// @Published: hydration happens during view body evaluation.
    private var poseDataCache: [UUID: [PoseDetectionResult]] = [:]

    private let sessionsDirectory: URL

    /// Pose data sidecars. Kept out of session files so launch stays fast, and
    /// excluded from backup because poses are regenerable from the video.
    private var posesDirectory: URL {
        sessionsDirectory.appendingPathComponent("Poses", isDirectory: true)
    }

    private var sessionsIndexURL: URL {
        return sessionsDirectory.appendingPathComponent("sessions_index.json")
    }

    private func sessionFileURL(for sessionId: UUID) -> URL {
        return sessionsDirectory.appendingPathComponent("\(sessionId.uuidString).json")
    }

    private func poseFileURL(for sessionId: UUID) -> URL {
        return posesDirectory.appendingPathComponent("\(sessionId.uuidString).json")
    }
    
    init(userDefaults: UserDefaults = .standard, sessionsDirectory: URL? = nil) {
        self.userDefaults = userDefaults
        self.sessionsDirectory = sessionsDirectory ?? FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask
        )[0].appendingPathComponent("Sessions", isDirectory: true)
        setupSessionsDirectory()
        migrateFromUserDefaultsIfNeeded()
        loadSessions()
    }
    
    func addSession(_ session: Session) {
        sessions.append(session)
        persistInteractiveSave(session)
        updateSessionsIndex()
    }
    
    func updateSession(_ session: Session) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            // A metadata-only edit preserves the previous poses. After a
            // failed sidecar write their only good copy may still be in memory.
            let latest: Session
            if pendingSaveIDs.contains(session.id), session.poseData == nil,
               let pendingPoses = sessions[index].poseData {
                latest = sessionByReplacingPoseData(session, poseData: pendingPoses)
            } else {
                latest = session
            }
            sessions[index] = latest
            persistInteractiveSave(latest)
            updateSessionsIndex()
        }
    }
    
    /// True once the saved record is removed. On failure, keep the clip available to retry.
    @discardableResult
    func deleteSession(_ session: Session) -> Bool {
        do {
            // Prepare any legacy edit before touching disk, but retain its source
            // until the current record is gone. A failure must leave both copies intact.
            let removeLegacyCopy = try pendingLegacyRemoval(of: session.id)
            try removeSessionFile(session.id)
            removeLegacyCopy?()
        } catch {
            Log.storage.error("SessionManager: Failed to delete session \(session.id): \(error.localizedDescription)")
            lastStorageError = "This clip couldn’t be deleted. Its video and tracking haven’t been removed. Try again."
            return false
        }
        sessions.removeAll { $0.id == session.id }
        deletePoseFile(session.id)
        // Reclaim the video unless another session still references the same file.
        let videoStillReferenced = sessions.contains { $0.videoURL == session.videoURL }
        if !videoStillReferenced {
            VideoStorage.deleteIfOwned(session.videoURL)
        }
        updateSessionsIndex()
        return true
    }

    /// Returns the session with pose data attached, loading the sidecar on first access.
    func hydratedSession(_ session: Session) -> Session {
        if let poseData = session.poseData, !poseData.isEmpty {
            return session
        }
        if let cached = poseDataCache[session.id] {
            return sessionByReplacingPoseData(session, poseData: cached)
        }
        guard let data = try? Data(contentsOf: poseFileURL(for: session.id)),
              let poseData = try? Self.makePoseDecoder().decode([PoseDetectionResult].self, from: data),
              !poseData.isEmpty else {
            return session
        }
        if poseDataCache.count > 4 {
            poseDataCache.removeAll() // bound memory; sidecars reload cheaply
        }
        poseDataCache[session.id] = poseData
        return sessionByReplacingPoseData(session, poseData: poseData)
    }

    /// The session's poses, read away from the main thread when they are not in memory yet.
    func loadPoseData(for session: Session) async -> [PoseDetectionResult] {
        await storedPoses(for: session) ?? []
    }

    /// nil means absent or unreadable; an empty array is a completed read with no poses.
    func storedPoses(for session: Session) async -> [PoseDetectionResult]? {
        if let poses = session.poseData { return poses }
        if let cached = poseDataCache[session.id] { return cached }
        let url = poseFileURL(for: session.id)
        let loaded = await Task.detached(priority: .userInitiated) { () -> [PoseDetectionResult]? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? Self.makePoseDecoder().decode([PoseDetectionResult].self, from: data)
        }.value
        if let loaded, sessions.contains(where: { $0.id == session.id }) {
            if poseDataCache.count > 4 { poseDataCache.removeAll() }
            poseDataCache[session.id] = loaded
        }
        return loaded
    }

    /// Live copy of the session (by id) with pose data attached.
    func currentSession(for session: Session) -> Session {
        hydratedSession(sessions.first { $0.id == session.id } ?? session)
    }

    private func sessionByReplacingPoseData(_ session: Session, poseData: [PoseDetectionResult]?) -> Session {
        Session(
            id: session.id,
            movementType: session.movementType,
            technique: session.technique,
            fightStance: session.fightStance,
            videoURL: session.videoURL,
            timestamp: session.timestamp,
            analysisResult: session.analysisResult,
            poseData: poseData,
            notes: session.notes,
            isRecordedLive: session.isRecordedLive
        )
    }
    
    /// Remove every session, its owned video, and the index (account deletion).
    func deleteAllData() {
        // Pending legacy records are user data too. Don't restore them on a later launch.
        userDefaults.removeObject(forKey: sessionsKey)
        userDefaults.set(true, forKey: migrationKey)
        HighlightExportFiles.shared.removeLeftovers()
        for session in sessions {
            do { try removeSessionFile(session.id) }
            catch { Log.storage.error("SessionManager: Failed to delete session file \(session.id): \(error.localizedDescription)") }
            deletePoseFile(session.id)
            VideoStorage.deleteIfOwned(session.videoURL)
        }
        // Also what is not in the list: clips that couldn't be read, and videos left by a crash.
        let fileManager = FileManager.default
        for directory in [sessionsDirectory, posesDirectory] {
            for url in (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where url.pathExtension == "json" {
                try? fileManager.removeItem(at: url)
            }
        }
        VideoStorage.deleteAllOwned()
        poseDataCache = [:]
        sessions = []
        updateSessionsIndex()
    }

    func sessionsForMovement(_ movementType: MovementType) -> [Session] {
        return sessions
            .filter { $0.movementType == movementType }
            .sorted { $0.timestamp > $1.timestamp }
    }
    
    func recentSessions(limit: Int = 5) -> [Session] {
        return Array(sessions.sorted { $0.timestamp > $1.timestamp }.prefix(limit))
    }
    
    // MARK: - File System Operations
    
    private func setupSessionsDirectory() {
        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true, attributes: nil)
            var posesURL = posesDirectory
            try fileManager.createDirectory(at: posesURL, withIntermediateDirectories: true, attributes: nil)
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try posesURL.setResourceValues(resourceValues)
        } catch {
            Log.storage.error("SessionManager: Failed to create sessions directory: \(error.localizedDescription)")
        }
    }

    /// Pose timestamps are frame times, so they need sub-second precision.
    /// `.iso8601` drops fractional seconds.
    private static func makePoseEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    /// Reads current sidecars and the ISO 8601 ones written by older builds.
    private nonisolated static func makePoseDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let seconds = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: seconds)
            }
            let text = try container.decode(String.self)
            guard let date = ISO8601DateFormatter().date(from: text) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid pose timestamp: \(text)"
                )
            }
            return date
        }
        return decoder
    }

    @discardableResult
    private func saveSession(_ session: Session, posesFirst: Bool = false) -> Bool {
        do {
            try writeSession(session, posesFirst: posesFirst)
            return true
        } catch {
            reportSaveFailure(session, error: error)
            return false
        }
    }

    private func writeSession(_ session: Session, posesFirst: Bool = false) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(sessionByReplacingPoseData(session, poseData: nil))
        // A migration must copy the poses before replacing/removing their original source.
        if posesFirst, let poses = session.poseData { try writePoses(poses, for: session.id) }
        try data.write(to: sessionFileURL(for: session.id), options: [.atomic])
        if !posesFirst, let poses = session.poseData { try writePoses(poses, for: session.id) }
    }

    private func writePoses(_ poses: [PoseDetectionResult], for id: UUID) throws {
        let bytes = try Self.makePoseEncoder().encode(poses)
        try bytes.write(to: poseFileURL(for: id), options: [.atomic])
        poseDataCache[id] = poses
    }

    private func reportSaveFailure(_ session: Session, error: Error) {
        Log.storage.error("SessionManager: Failed to save session \(session.id): \(error.localizedDescription)")
        lastStorageError = "Your session couldn't be saved (\(error.localizedDescription)). Free up storage and try again."
    }

    private func loadSession(from fileURL: URL) -> Session? {
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let session = try decoder.decode(Session.self, from: data)
            if session.poseData != nil {
                // Keep the inline source if the new sidecar cannot be written.
                if saveSession(session, posesFirst: true) {
                    return sessionByReplacingPoseData(session, poseData: nil)
                }
            }
            return session
        } catch {
            Log.storage.error("SessionManager: Failed to load session from \(fileURL.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    private func removeSessionFile(_ sessionId: UUID) throws {
        do {
            try FileManager.default.removeItem(at: sessionFileURL(for: sessionId))
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // A session whose initial save failed has no record on disk.
        }
    }

    private func deletePoseFile(_ sessionId: UUID) {
        poseDataCache[sessionId] = nil
        let fileURL = poseFileURL(for: sessionId)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
    
    private func updateSessionsIndex() {
        let metadata = sessions.map { SessionMetadata(from: $0) }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(metadata)
            try data.write(to: sessionsIndexURL, options: [.atomic])
        } catch {
            Log.storage.error("SessionManager: Failed to update sessions index: \(error.localizedDescription)")
        }
    }
    
    private func loadSessions() {
        // First, try to load from index and then load full session data
        guard let indexData = try? Data(contentsOf: sessionsIndexURL) else {
            // No index file exists yet, try to load from individual files
            loadSessionsFromFiles()
            return
        }
        
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let metadata = try decoder.decode([SessionMetadata].self, from: indexData)
            
            // Load full session data for each metadata entry
            var loadedSessions: [Session] = []
            for meta in metadata {
                let fileURL = sessionFileURL(for: meta.id)
                if let session = loadSession(from: fileURL) {
                    loadedSessions.append(session)
                } else {
                    Log.storage.warning("SessionManager: Session file missing for \(meta.id), skipping")
                }
            }

            // A clip that couldn't be read on an earlier launch has dropped out of the index.
            let listed = Set(metadata.map(\.id))
            let unlisted = sessionFiles().filter { url in
                UUID(uuidString: url.deletingPathExtension().lastPathComponent).map { !listed.contains($0) } ?? false
            }
            let found = unlisted.compactMap(loadSession(from:))
            sessions = loadedSessions + found
            if !found.isEmpty { updateSessionsIndex() }
        } catch {
            Log.storage.error("SessionManager: Failed to load sessions index: \(error.localizedDescription)")
            // Fallback: try loading from individual files
            loadSessionsFromFiles()
        }
    }
    
    /// Every saved session file, without the index and the poses.
    private func sessionFiles() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sessionsDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" && $0.lastPathComponent != sessionsIndexURL.lastPathComponent }
    }

    private func loadSessionsFromFiles() {
        sessions = sessionFiles().compactMap(loadSession(from:)).sorted { $0.timestamp > $1.timestamp }
        // Update index with loaded sessions
        updateSessionsIndex()
    }
    
    // MARK: - Migration
    
    private func decodeLegacySessions(_ data: Data) throws -> [Session] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([Session].self, from: data)
        } catch {
            decoder.dateDecodingStrategy = .deferredToDate
            return try decoder.decode([Session].self, from: data)
        }
    }

    private func pendingLegacyRemoval(of id: UUID) throws -> (() -> Void)? {
        guard !userDefaults.bool(forKey: migrationKey),
              let source = userDefaults.data(forKey: sessionsKey),
              // Data that can't be read can't bring this clip back, so it must not block deleting.
              let pending = try? decodeLegacySessions(source) else { return nil }
        let remaining = pending.filter { $0.id != id }
        guard remaining.count != pending.count else { return nil }
        let data = try encodePendingMigration(remaining)
        return { self.storePendingMigration(data) }
    }

    private func encodePendingMigration(_ pending: [Session]) throws -> Data? {
        // Default date coding preserves fractional pose timestamps and the legacy decoder supports it.
        try pending.isEmpty ? nil : JSONEncoder().encode(pending)
    }

    private func storePendingMigration(_ data: Data?) {
        if let data {
            userDefaults.set(data, forKey: sessionsKey)
        } else {
            userDefaults.removeObject(forKey: sessionsKey)
            userDefaults.set(true, forKey: migrationKey)
        }
    }

    private func migrateFromUserDefaultsIfNeeded() {
        guard !userDefaults.bool(forKey: migrationKey) else { return }
        guard let data = userDefaults.data(forKey: sessionsKey) else {
            userDefaults.set(true, forKey: migrationKey)
            return
        }

        do {
            let oldSessions = try decodeLegacySessions(data)
            var pending: [Session] = []
            for old in oldSessions {
                do {
                    try migrateSession(old)
                } catch {
                    reportSaveFailure(old, error: error)
                    pending.append(old)
                }
            }
            storePendingMigration(try encodePendingMigration(pending))
        } catch {
            // Leave the original source intact on a decode/encode failure.
            Log.storage.error("SessionManager: Failed to migrate sessions from UserDefaults: \(error.localizedDescription)")
            lastStorageError = "Your older sessions couldn't be restored. The original data is still saved."
        }
        // loadSessions() reconciles the index with the session files, including
        // files written here. Never replace the index with the legacy list.
    }

    private func migrateSession(_ old: Session) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let url = sessionFileURL(for: old.id)
        if FileManager.default.fileExists(atPath: url.path) {
            // If an existing copy is temporarily unreadable, don't replace it
            // with stale data. Keep the legacy source and retry on a later launch.
            let existing = try decoder.decode(Session.self, from: Data(contentsOf: url))
            guard existing.id == old.id else { throw CocoaError(.fileReadCorruptFile) }
            // A previous attempt or a newer edit may already have saved this id.
            // The disk record wins. Only fill in a missing sidecar from the old
            // source when its orientation matches; a newer readable sidecar wins too.
            if existing.poseData == nil, existing.isRecordedLive == old.isRecordedLive,
               let oldPoses = old.poseData {
                let data = try? Data(contentsOf: poseFileURL(for: old.id))
                let existingPoses = data.flatMap { try? Self.makePoseDecoder().decode([PoseDetectionResult].self, from: $0) }
                if existingPoses == nil { try writePoses(oldPoses, for: old.id) }
            }
            return
        }

        // Copy poses first so a failed write cannot leave a new metadata record
        // without the poses that were part of the legacy record.
        try writeSession(old, posesFirst: true)
    }
}

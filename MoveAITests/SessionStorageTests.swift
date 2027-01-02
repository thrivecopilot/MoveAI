//
//  SessionStorageTests.swift
//  MoveAITests
//
//  Video storage lifecycle: sessions persist portable video file names (not
//  absolute container paths), imported videos move out of tmp, and deleting a
//  session reclaims its video file.
//

import XCTest
@testable import MoveAI

@MainActor
final class SessionStorageTests: XCTestCase {

    private var documents: URL!
    private var sessionsDirectory: URL!
    private var createdFiles: [URL] = []

    override func setUp() async throws {
        documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        sessionsDirectory = documents.appendingPathComponent("Sessions", isDirectory: true)
        try? FileManager.default.removeItem(at: sessionsDirectory)
        // Skip the one-time UserDefaults migration inside SessionManager.init.
        UserDefaults.standard.set(true, forKey: "sessions_migrated_to_files")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: sessionsDirectory)
        for url in createdFiles {
            try? FileManager.default.removeItem(at: url)
        }
        createdFiles = []
    }

    // MARK: - Helpers

    private func makeVideoFile(named name: String, in directory: URL? = nil) throws -> URL {
        let url = (directory ?? documents).appendingPathComponent(name)
        try Data("fake video".utf8).write(to: url)
        createdFiles.append(url)
        return url
    }

    private func makeSession(videoURL: URL) -> Session {
        Session(movementType: .squat, videoURL: videoURL)
    }

    private func encodeToJSON(_ session: Session) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return String(data: try encoder.encode(session), encoding: .utf8)!
    }

    private func decodeSession(fromJSON json: String) throws -> Session {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Session.self, from: Data(json.utf8))
    }

    func testFailedSaveRemainsVisibleUntilAcknowledged() throws {
        let manager = SessionManager()
        let session = makeSession(videoURL: try makeVideoFile(named: "storage_error.mov"))
        let blocked = sessionsDirectory.appendingPathComponent("\(session.id.uuidString).json", isDirectory: true)
        // The target is a directory rather than a file. Atomic session writes must fail.
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
        manager.addSession(session)
        let message = try XCTUnwrap(manager.lastStorageError)
        XCTAssertTrue(message.contains("couldn't be saved"))

        // Success elsewhere must not conceal the previously unreported failure.
        manager.addSession(makeSession(videoURL: try makeVideoFile(named: "storage_success.mov")))
        XCTAssertEqual(manager.lastStorageError, message)
        manager.acknowledgeStorageError("old failure")
        XCTAssertEqual(manager.lastStorageError, message)
        manager.acknowledgeStorageError(message)
        XCTAssertNil(manager.lastStorageError)

        // A subsequent failed write creates a fresh notice.
        manager.updateSession(session)
        XCTAssertNotNil(manager.lastStorageError)
    }


    // MARK: - Retrying interactive session saves

    private func blockSave(_ session: Session, sidecar: Bool = false) throws -> URL {
        let base = sidecar ? sessionsDirectory.appendingPathComponent("Poses") : sessionsDirectory!
        let record = base.appendingPathComponent(session.id.uuidString + ".json")
        try FileManager.default.createDirectory(at: record, withIntermediateDirectories: false)
        return record
    }

    func testRetryAfterFullRecordWriteFailureSavesSameClipOnce() throws {
        let manager = SessionManager()
        let video = try makeVideoFile(named: "retry-record.mov")
        let clip = Session(movementType: .squat, videoURL: video, poseData: makePoseData())
        let blocked = try blockSave(clip)
        manager.addSession(clip)
        manager.retrySave(for: clip.id) // still blocked
        XCTAssertEqual(manager.sessions.map(\.id), [clip.id])
        XCTAssertEqual(manager.nextPendingSave?.id, clip.id)
        XCTAssertTrue(SessionManager().sessions.isEmpty, "An index entry isn't a saved session")
        manager.acknowledgeStorageError(try XCTUnwrap(manager.lastStorageError))
        XCTAssertNil(manager.lastStorageError)
        XCTAssertEqual(manager.nextPendingSave?.id, clip.id, "Acknowledging a notice must not discard the retry")
        try FileManager.default.removeItem(at: blocked)
        manager.retrySave(for: clip.id)
        manager.retrySave(for: clip.id) // stale tap
        XCTAssertNil(manager.nextPendingSave)
        XCTAssertNil(manager.lastStorageError)
        let reopened = SessionManager()
        XCTAssertEqual(reopened.sessions.map(\.id), [clip.id])
        let restored = reopened.hydratedSession(try XCTUnwrap(reopened.sessions.first))
        XCTAssertEqual(restored.videoURL, video)
        XCTAssertEqual(restored.poseData?.count, 3)
        XCTAssertEqual(try Data(contentsOf: video), Data("fake video".utf8))
    }

    func testRetryAfterSidecarFailureKeepsLatestEditsAndUnwrittenPoses() throws {
        let manager = SessionManager()
        let video = try makeVideoFile(named: "retry-poses.mov")
        let clip = Session(movementType: .squat, videoURL: video, poseData: makePoseData(frames: 5))
        let blocked = try blockSave(clip, sidecar: true)
        manager.addSession(clip)
        // Metadata-only saves normally keep the existing sidecar.
        manager.updateSession(Session(id: clip.id, movementType: .squat, videoURL: video,
                                      timestamp: clip.timestamp, analysisResult: AnalysisResult(score: 82, feedback: []),
                                      notes: "Latest synthetic note"))
        XCTAssertEqual(manager.nextPendingSave?.id, clip.id)
        try FileManager.default.removeItem(at: blocked)
        manager.retrySave(for: clip.id)
        let reopened = SessionManager()
        let saved = reopened.hydratedSession(try XCTUnwrap(reopened.sessions.first))
        XCTAssertEqual(saved.id, clip.id)
        XCTAssertEqual(saved.analysisResult?.score, 82)
        XCTAssertEqual(saved.notes, "Latest synthetic note")
        XCTAssertEqual(saved.poseData?.map(\.frameIndex), [0, 1, 2, 3, 4])
        XCTAssertNil(manager.nextPendingSave)
        XCTAssertNil(manager.lastStorageError)
    }

    func testMultiplePendingSavesStayBoundToTheirIDs() throws {
        let manager = SessionManager()
        let a = makeSession(videoURL: try makeVideoFile(named: "retry-a.mov"))
        let b = makeSession(videoURL: try makeVideoFile(named: "retry-b.mov"))
        let c = makeSession(videoURL: try makeVideoFile(named: "retry-c.mov"))
        let blockedA = try blockSave(a), blockedB = try blockSave(b)
        manager.addSession(a)
        manager.addSession(b)
        let bNotice = try XCTUnwrap(manager.lastStorageError)
        manager.addSession(c)
        XCTAssertEqual(manager.nextPendingSave?.id, a.id)
        XCTAssertEqual(manager.lastStorageError, bNotice)
        try FileManager.default.removeItem(at: blockedA)
        manager.retrySave(for: a.id)
        XCTAssertEqual(manager.nextPendingSave?.id, b.id)
        XCTAssertEqual(manager.lastStorageError, bNotice, "Saving A must not clear B's later warning")
        try FileManager.default.removeItem(at: blockedB)
        manager.retrySave(for: b.id)
        XCTAssertNil(manager.nextPendingSave)
        XCTAssertNil(manager.lastStorageError)
        let ids = SessionManager().sessions.map(\.id)
        XCTAssertEqual(Set(ids), Set([a.id, b.id, c.id]))
        XCTAssertEqual(ids.count, 3)
    }

    func testRetryNeverRecreatesRemovedSessionOrClearsUnrelatedNotice() throws {
        let manager = SessionManager()
        let clip = makeSession(videoURL: try makeVideoFile(named: "retry-removed.mov"))
        let blocked = try blockSave(clip)
        manager.addSession(clip)
        manager.lastStorageError = "A different storage operation failed."
        try FileManager.default.removeItem(at: blocked)
        XCTAssertTrue(manager.deleteSession(clip))
        manager.retrySave(for: clip.id)
        XCTAssertNil(manager.nextPendingSave)
        XCTAssertEqual(manager.lastStorageError, "A different storage operation failed.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: blocked.path))
        XCTAssertTrue(SessionManager().sessions.isEmpty)
    }

    // MARK: - Legacy defaults migration

    private func migrationDefaults() throws -> (UserDefaults, String) {
        let suite = "SessionMigrationTests.\(UUID().uuidString)"
        return (try XCTUnwrap(UserDefaults(suiteName: suite)), suite)
    }

    func testMigrationRetriesOnlyFailedRecordsAndPreservesNewerEdits() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_first.mov"),
                            notes: "original note")
        let poses = (0..<3).map {
            PoseDetectionResult(keypoints: [], frameIndex: $0, timestamp: Date(timeIntervalSince1970: Double($0) / 30))
        }
        let second = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_second.mov"),
                             analysisResult: AnalysisResult(score: 82, feedback: []), poseData: poses, notes: "second note")
        defaults.set(try JSONEncoder().encode([first, second]), forKey: "saved_sessions")
        let blocked = sessionsDirectory.appendingPathComponent("\(second.id.uuidString).json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)

        let partial = SessionManager(userDefaults: defaults)
        XCTAssertFalse(defaults.bool(forKey: "sessions_migrated_to_files"))
        XCTAssertNotNil(defaults.data(forKey: "saved_sessions"))
        XCTAssertNotNil(partial.lastStorageError)
        XCTAssertEqual(partial.sessions.map(\.id), [first.id])
        partial.updateSession(Session(id: first.id, movementType: .squat, videoURL: first.videoURL,
                                      timestamp: first.timestamp, notes: "newer note"))

        try FileManager.default.removeItem(at: blocked)
        let reloaded = SessionManager(userDefaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: "sessions_migrated_to_files"))
        XCTAssertNil(defaults.data(forKey: "saved_sessions"))
        XCTAssertEqual(Set(reloaded.sessions.map(\.id)), Set([first.id, second.id]))
        XCTAssertEqual(reloaded.sessions.count, 2)
        XCTAssertEqual(reloaded.sessions.first { $0.id == first.id }?.notes, "newer note")
        let recovered = try XCTUnwrap(reloaded.sessions.first { $0.id == second.id })
        XCTAssertEqual(recovered.notes, "second note")
        XCTAssertEqual(recovered.score, 82)
        let recoveredPoses = try XCTUnwrap(reloaded.hydratedSession(recovered).poseData)
        XCTAssertEqual(recoveredPoses.count, 3)
        XCTAssertEqual(recoveredPoses[2].timestamp.timeIntervalSince1970, 2.0 / 30, accuracy: 0.0001)
        XCTAssertEqual(SessionManager(userDefaults: defaults).sessions.count, 2)
    }

    func testMigrationRetainsSourceWhenPoseSidecarWriteFails() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_poses.mov"),
                          poseData: makePoseData(), notes: "old note")
        defaults.set(try JSONEncoder().encode([old]), forKey: "saved_sessions")
        let blocked = sessionsDirectory.appendingPathComponent("Poses/\(old.id.uuidString).json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let partial = SessionManager(userDefaults: defaults)
        XCTAssertFalse(defaults.bool(forKey: "sessions_migrated_to_files"))
        XCTAssertNotNil(defaults.data(forKey: "saved_sessions"))
        XCTAssertNotNil(partial.lastStorageError)
        try FileManager.default.removeItem(at: blocked)

        // Simulate a previously migrated record or an intervening edit with a newer sidecar.
        partial.addSession(Session(id: old.id, movementType: .squat, videoURL: old.videoURL,
                                   timestamp: old.timestamp, poseData: makePoseData(frames: 5), notes: "newer note"))
        let reloaded = SessionManager(userDefaults: defaults)
        let loaded = try XCTUnwrap(reloaded.sessions.first { $0.id == old.id })
        XCTAssertEqual(reloaded.sessions.count, 1)
        XCTAssertEqual(loaded.notes, "newer note")
        XCTAssertEqual(reloaded.hydratedSession(loaded).poseData?.count, 5)
        XCTAssertTrue(defaults.bool(forKey: "sessions_migrated_to_files"))
        XCTAssertNil(defaults.data(forKey: "saved_sessions"))
    }

    func testDeleteAllClearsPendingLegacyMigration() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_pending.mov"))
        defaults.set(try JSONEncoder().encode([old]), forKey: "saved_sessions")
        let blocked = sessionsDirectory.appendingPathComponent("\(old.id.uuidString).json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let manager = SessionManager(userDefaults: defaults)
        XCTAssertNotNil(defaults.data(forKey: "saved_sessions"))
        manager.deleteAllData()
        XCTAssertNil(defaults.data(forKey: "saved_sessions"))
        XCTAssertTrue(defaults.bool(forKey: "sessions_migrated_to_files"))
        XCTAssertTrue(SessionManager(userDefaults: defaults).sessions.isEmpty)
    }


    func testMigrationRetriesFailedPoseWriteWithoutDiscardingLegacySource() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_retry.mov"),
                          poseData: makePoseData(), notes: "retry note")
        defaults.set(try JSONEncoder().encode([old]), forKey: "saved_sessions")
        let blocked = sessionsDirectory.appendingPathComponent("Poses/\(old.id.uuidString).json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let manager = SessionManager(userDefaults: defaults)
        XCTAssertTrue(manager.sessions.isEmpty)
        XCTAssertNotNil(defaults.data(forKey: "saved_sessions"))
        try FileManager.default.removeItem(at: blocked)
        let reloaded = SessionManager(userDefaults: defaults)
        let loaded = try XCTUnwrap(reloaded.sessions.first { $0.id == old.id })
        XCTAssertEqual(loaded.notes, "retry note")
        XCTAssertEqual(reloaded.hydratedSession(loaded).poseData?.count, 3)
        XCTAssertTrue(defaults.bool(forKey: "sessions_migrated_to_files"))
    }

    func testSuccessfulLegacyTransferDoesNotResurrectDeletedSessionOnRetry() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_delete.mov"))
        let second = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_later.mov"))
        defaults.set(try JSONEncoder().encode([first, second]), forKey: "saved_sessions")
        let blocked = sessionsDirectory.appendingPathComponent("\(second.id.uuidString).json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let partial = SessionManager(userDefaults: defaults)
        partial.deleteSession(first)
        try FileManager.default.removeItem(at: blocked)
        let reloaded = SessionManager(userDefaults: defaults)
        XCTAssertEqual(reloaded.sessions.map(\.id), [second.id])
        XCTAssertTrue(defaults.bool(forKey: "sessions_migrated_to_files"))
    }

    func testUnreadableLegacyPayloadIsNotMarkedMigrated() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let original = Data("unreadable legacy data".utf8)
        defaults.set(original, forKey: "saved_sessions")
        let manager = SessionManager(userDefaults: defaults)
        XCTAssertEqual(defaults.data(forKey: "saved_sessions"), original)
        XCTAssertFalse(defaults.bool(forKey: "sessions_migrated_to_files"))
        XCTAssertNotNil(manager.lastStorageError)
    }


    func testMigrationKeepsUnreadableExistingRecordAndRetriesAfterRepair() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = Session(movementType: .squat, videoURL: try makeVideoFile(named: "migration_unreadable.mov"),
                          poseData: makePoseData(), notes: "old note")
        defaults.set(try JSONEncoder().encode([old]), forKey: "saved_sessions")
        try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
        let file = sessionsDirectory.appendingPathComponent("\(old.id.uuidString).json")
        let unreadable = Data("temporarily unreadable".utf8)
        try unreadable.write(to: file)

        let partial = SessionManager(userDefaults: defaults)
        XCTAssertNotNil(partial.lastStorageError)
        XCTAssertEqual(try Data(contentsOf: file), unreadable)
        XCTAssertNotNil(defaults.data(forKey: "saved_sessions"))
        // Once the current file is readable again, preserve its updated notes and
        // copy in the old pose data if no sidecar has been written.
        let newer = Session(id: old.id, movementType: .squat, videoURL: old.videoURL,
                            timestamp: old.timestamp, notes: "newer note")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(newer).write(to: file)
        let reloaded = SessionManager(userDefaults: defaults)
        let recovered = try XCTUnwrap(reloaded.sessions.first { $0.id == old.id })
        XCTAssertEqual(recovered.notes, "newer note")
        XCTAssertEqual(reloaded.hydratedSession(recovered).poseData?.count, 3)
        XCTAssertTrue(defaults.bool(forKey: "sessions_migrated_to_files"))
    }

    // MARK: - Codable portability

    func testOwnedVideoEncodesFileNameNotAbsolutePath() throws {
        let videoURL = try makeVideoFile(named: "squat_test_encode.mov")
        let json = try encodeToJSON(makeSession(videoURL: videoURL))

        XCTAssertTrue(json.contains("\"videoFileName\""), "Owned videos must persist as a file name")
        XCTAssertTrue(json.contains("squat_test_encode.mov"))
        XCTAssertFalse(
            json.contains(documents.path),
            "Session JSON must not contain the absolute container path (it changes across app updates)"
        )
    }

    func testFileNameDecodesAgainstCurrentContainer() throws {
        let videoURL = try makeVideoFile(named: "squat_test_decode.mov")
        let json = try encodeToJSON(makeSession(videoURL: videoURL))

        let decoded = try decodeSession(fromJSON: json)
        XCTAssertEqual(decoded.videoURL.standardizedFileURL, videoURL.standardizedFileURL)
    }

    func testLegacyAbsoluteURLFromStaleContainerResolvesToDocuments() throws {
        // Older builds persisted absolute URLs; after an app update the container
        // UUID differs, so the stored path is dead but the file name survives.
        let videoURL = try makeVideoFile(named: "legacy_squat.mov")
        let staleURL = "file:///var/mobile/Containers/Data/Application/DEAD-BEEF/Documents/legacy_squat.mov"
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","movementType":"squat",\
        "timestamp":"2026-01-01T00:00:00Z","isRecordedLive":true,"videoURL":"\(staleURL)"}
        """

        let decoded = try decodeSession(fromJSON: json)
        XCTAssertEqual(decoded.videoURL.standardizedFileURL, videoURL.standardizedFileURL)
    }

    func testLegacyAbsoluteURLKeptWhenFileStillExists() throws {
        let liveURL = try makeVideoFile(named: "still_alive.mov", in: FileManager.default.temporaryDirectory)
        let json = """
        {"id":"11111111-2222-3333-4444-555555555555","movementType":"squat",\
        "timestamp":"2026-01-01T00:00:00Z","isRecordedLive":false,"videoURL":"\(liveURL.absoluteString)"}
        """

        let decoded = try decodeSession(fromJSON: json)
        XCTAssertEqual(decoded.videoURL.standardizedFileURL, liveURL.standardizedFileURL)
    }

    func testNonOwnedVideoURLRoundTrips() throws {
        // Bundle fixtures / preview URLs are not in Documents and must survive as-is.
        let bundleish = URL(fileURLWithPath: "/dev/null")
        let json = try encodeToJSON(makeSession(videoURL: bundleish))
        XCTAssertTrue(json.contains("\"videoURL\""))

        let decoded = try decodeSession(fromJSON: json)
        XCTAssertEqual(decoded.videoURL.standardizedFileURL, bundleish.standardizedFileURL)
    }

    // MARK: - Import out of tmp

    func testImportMovesVideoOutOfTemporaryDirectory() throws {
        let tempURL = try makeVideoFile(named: "incoming.mov", in: FileManager.default.temporaryDirectory)

        let permanentURL = try VideoStorage.importToPermanentStorage(tempURL)
        createdFiles.append(permanentURL)

        XCTAssertTrue(VideoStorage.isOwned(permanentURL), "Imported video must land in Documents")
        XCTAssertTrue(FileManager.default.fileExists(atPath: permanentURL.path))
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: tempURL.path),
            "Original must be moved (tmp is purgeable)"
        )
        XCTAssertEqual(permanentURL.pathExtension, "mov")
    }

    // MARK: - Deletion reclaims the video

    func testFailedRecordDeletionKeepsClipIntactForRetry() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = SessionManager(userDefaults: defaults)
        let fm = FileManager.default
        let video = try makeVideoFile(named: "imported_\(UUID().uuidString).mov")
        let session = Session(movementType: .squat, videoURL: video, poseData: [])
        manager.addSession(session)
        // Simulate an interrupted migration with a second, still-pending copy.
        let pending = try JSONEncoder().encode([session])
        defaults.set(pending, forKey: "saved_sessions")
        defaults.set(false, forKey: "sessions_migrated_to_files")
        let record = sessionsDirectory.appendingPathComponent("\(session.id).json")
        let poses = sessionsDirectory.appendingPathComponent("Poses/\(session.id).json")
        XCTAssertTrue(fm.fileExists(atPath: record.path))
        XCTAssertTrue(fm.fileExists(atPath: poses.path))
        let oldPermissions = try XCTUnwrap(fm.attributesOfItem(atPath: sessionsDirectory.path)[.posixPermissions] as? NSNumber)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: sessionsDirectory.path)
        defer { try? fm.setAttributes([.posixPermissions: oldPermissions], ofItemAtPath: sessionsDirectory.path) }
        let probe = sessionsDirectory.appendingPathComponent("permission-check")
        if fm.createFile(atPath: probe.path, contents: Data()) {
            throw XCTSkip("This process can write to read-only directories")
        }
        XCTAssertFalse(manager.deleteSession(session))
        XCTAssertTrue(manager.sessions.contains { $0.id == session.id }, "Keep the row when the record cannot be removed")
        XCTAssertNotNil(manager.lastStorageError, "Explain the failed deletion")
        XCTAssertEqual(defaults.data(forKey: "saved_sessions"), pending)
        XCTAssertTrue(fm.fileExists(atPath: video.path), "Do not remove the playable video")
        XCTAssertTrue(fm.fileExists(atPath: poses.path), "Do not remove the tracking")
        try fm.setAttributes([.posixPermissions: oldPermissions], ofItemAtPath: sessionsDirectory.path)
        let reopened = SessionManager(userDefaults: defaults)
        XCTAssertTrue(reopened.sessions.contains { $0.id == session.id })
        XCTAssertTrue(reopened.deleteSession(session))
        XCTAssertFalse(fm.fileExists(atPath: record.path))
        XCTAssertFalse(fm.fileExists(atPath: poses.path))
        XCTAssertFalse(fm.fileExists(atPath: video.path))
        XCTAssertFalse(SessionManager(userDefaults: defaults).sessions.contains { $0.id == session.id })
    }

    /// Old session data that can't be read stays on the phone for good, so it must not block deleting.
    func testUnreadableOldSessionDataDoesNotBlockDeleting() throws {
        let (defaults, suite) = try migrationDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let unreadable = Data("not a session list".utf8)
        defaults.set(unreadable, forKey: "saved_sessions")
        let manager = SessionManager(userDefaults: defaults)
        let video = try makeVideoFile(named: "imported_\(UUID().uuidString).mov")
        let session = makeSession(videoURL: video)
        manager.addSession(session)
        XCTAssertTrue(manager.deleteSession(session))
        XCTAssertFalse(manager.sessions.contains { $0.id == session.id })
        XCTAssertFalse(FileManager.default.fileExists(atPath: video.path))
        XCTAssertEqual(defaults.data(forKey: "saved_sessions"), unreadable, "Keep the old data as it is")
    }

    func testDeletingClipWithNoRecordStillReclaimsItsVideo() throws {
        let manager = SessionManager()
        let video = try makeVideoFile(named: "imported_\(UUID().uuidString).mov")
        let session = makeSession(videoURL: video)
        manager.addSession(session)
        try FileManager.default.removeItem(at: sessionsDirectory.appendingPathComponent("\(session.id).json"))
        XCTAssertTrue(manager.deleteSession(session))
        XCTAssertFalse(manager.sessions.contains { $0.id == session.id })
        XCTAssertFalse(FileManager.default.fileExists(atPath: video.path))
    }

    func testDeleteSessionRemovesOwnedVideo() throws {
        let videoURL = try makeVideoFile(named: "to_delete.mov")
        let manager = SessionManager()
        let session = makeSession(videoURL: videoURL)
        manager.addSession(session)

        manager.deleteSession(session)

        XCTAssertFalse(FileManager.default.fileExists(atPath: videoURL.path))
    }

    func testDeleteSessionKeepsVideoSharedWithAnotherSession() throws {
        let videoURL = try makeVideoFile(named: "shared.mov")
        let manager = SessionManager()
        let first = makeSession(videoURL: videoURL)
        let second = makeSession(videoURL: videoURL)
        manager.addSession(first)
        manager.addSession(second)

        manager.deleteSession(first)

        XCTAssertTrue(
            FileManager.default.fileExists(atPath: videoURL.path),
            "Video still referenced by another session must not be deleted"
        )
    }

    func testDeleteSessionNeverTouchesNonOwnedFiles() throws {
        let outsideURL = try makeVideoFile(named: "outside.mov", in: FileManager.default.temporaryDirectory)
        let manager = SessionManager()
        let session = makeSession(videoURL: outsideURL)
        manager.addSession(session)

        manager.deleteSession(session)

        XCTAssertTrue(
            FileManager.default.fileExists(atPath: outsideURL.path),
            "Files outside the videos directory are not owned and must not be deleted"
        )
    }

    func testDeleteAllDataRemovesAppHighlightExports() throws {
        let file = try HighlightExportFiles.shared.makeExport(for: .running)
        try Data([1]).write(to: file.url)
        SessionManager().deleteAllData()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
    }

    // MARK: - Pose data sidecars

    private func makePoseData(frames: Int = 3) -> [PoseDetectionResult] {
        (0..<frames).map { index in
            PoseDetectionResult(
                keypoints: [
                    PoseKeypoint(name: "leftHip", position: CGPoint(x: 0.4, y: 0.5), confidence: 0.9),
                    PoseKeypoint(name: "rightHip", position: CGPoint(x: 0.6, y: 0.5), confidence: 0.9),
                ],
                frameIndex: index
            )
        }
    }

    private func sessionsDir() -> URL { sessionsDirectory }

    func testPoseDataSavedToSidecarNotSessionFile() throws {
        let videoURL = try makeVideoFile(named: "sidecar.mov")
        let manager = SessionManager()
        let session = Session(movementType: .squat, videoURL: videoURL, poseData: makePoseData())
        manager.addSession(session)

        let sessionFile = sessionsDir().appendingPathComponent("\(session.id.uuidString).json")
        let poseFile = sessionsDir().appendingPathComponent("Poses/\(session.id.uuidString).json")
        let sessionJSON = String(data: try Data(contentsOf: sessionFile), encoding: .utf8)!

        XCTAssertFalse(sessionJSON.contains("poseData"), "Session file must not embed pose data")
        XCTAssertTrue(FileManager.default.fileExists(atPath: poseFile.path), "Pose sidecar must exist")
    }

    func testReloadedSessionHydratesPoseDataOnDemand() throws {
        let videoURL = try makeVideoFile(named: "hydrate.mov")
        let manager = SessionManager()
        let session = Session(movementType: .squat, videoURL: videoURL, poseData: makePoseData(frames: 5))
        manager.addSession(session)

        let reloaded = SessionManager()
        let loaded = try XCTUnwrap(reloaded.sessions.first { $0.id == session.id })
        XCTAssertNil(loaded.poseData, "Sessions must load without pose data at launch")

        let hydrated = reloaded.hydratedSession(loaded)
        XCTAssertEqual(hydrated.poseData?.count, 5, "Hydration must restore the sidecar pose data")
    }

    func testPoseTimestampsKeepSubSecondPrecisionAfterReload() throws {
        let videoURL = try makeVideoFile(named: "precision.mov")
        let poses = (0..<4).map {
            PoseDetectionResult(keypoints: [], frameIndex: $0, timestamp: Date(timeIntervalSince1970: Double($0) / 30.0))
        }
        let session = Session(movementType: .squat, videoURL: videoURL, poseData: poses)
        SessionManager().addSession(session)

        let reloaded = SessionManager()
        let loaded = try XCTUnwrap(reloaded.sessions.first { $0.id == session.id })
        let hydrated = try XCTUnwrap(reloaded.hydratedSession(loaded).poseData)
        XCTAssertEqual(hydrated.count, 4)
        XCTAssertEqual(hydrated[3].timestamp.timeIntervalSince1970, 0.1, accuracy: 0.0001)
    }

    func testReadsPoseSidecarWrittenWithISO8601Dates() throws {
        let videoURL = try makeVideoFile(named: "iso_sidecar.mov")
        let session = Session(movementType: .squat, videoURL: videoURL, poseData: makePoseData(frames: 3))
        SessionManager().addSession(session)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let poseFile = sessionsDir().appendingPathComponent("Poses/\(session.id.uuidString).json")
        try encoder.encode(session.poseData!).write(to: poseFile)

        let reloaded = SessionManager()
        let loaded = try XCTUnwrap(reloaded.sessions.first { $0.id == session.id })
        XCTAssertEqual(reloaded.hydratedSession(loaded).poseData?.count, 3)
    }

    func testLegacyInlinePoseDataIsSplitOnLoad() throws {
        let videoURL = try makeVideoFile(named: "legacy_inline.mov")
        let session = Session(movementType: .squat, videoURL: videoURL, poseData: makePoseData(frames: 4))

        // Write a legacy-format file: pose data inline in the session JSON.
        try FileManager.default.createDirectory(at: sessionsDir(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var legacy = try JSONSerialization.jsonObject(
            with: encoder.encode(session), options: []
        ) as! [String: Any]
        let poseJSON = try JSONSerialization.jsonObject(
            with: encoder.encode(session.poseData!), options: []
        )
        legacy["poseData"] = poseJSON
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        let sessionFile = sessionsDir().appendingPathComponent("\(session.id.uuidString).json")
        try legacyData.write(to: sessionFile)

        let manager = SessionManager()
        let loaded = try XCTUnwrap(manager.sessions.first { $0.id == session.id })
        XCTAssertNil(loaded.poseData, "Inline pose data must be stripped from memory")

        let poseFile = sessionsDir().appendingPathComponent("Poses/\(session.id.uuidString).json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: poseFile.path), "Migration must write the sidecar")
        let rewritten = String(data: try Data(contentsOf: sessionFile), encoding: .utf8)!
        XCTAssertFalse(rewritten.contains("poseData"), "Migration must rewrite the session file without poses")
        XCTAssertEqual(manager.hydratedSession(loaded).poseData?.count, 4)
    }

    func testUpdateWithoutPoseDataPreservesSidecar() throws {
        let videoURL = try makeVideoFile(named: "preserve.mov")
        let manager = SessionManager()
        let session = Session(movementType: .squat, videoURL: videoURL, poseData: makePoseData(frames: 2))
        manager.addSession(session)

        // Views construct updates from non-hydrated copies (poseData == nil).
        let update = Session(
            id: session.id,
            movementType: session.movementType,
            videoURL: session.videoURL,
            timestamp: session.timestamp,
            poseData: nil,
            notes: "new note"
        )
        manager.updateSession(update)

        let reloaded = SessionManager()
        let loaded = try XCTUnwrap(reloaded.sessions.first { $0.id == session.id })
        XCTAssertEqual(loaded.notes, "new note")
        XCTAssertEqual(
            reloaded.hydratedSession(loaded).poseData?.count, 2,
            "An update without pose data must not destroy the sidecar"
        )
    }

    func testDeleteSessionRemovesPoseSidecar() throws {
        let videoURL = try makeVideoFile(named: "sidecar_delete.mov")
        let manager = SessionManager()
        let session = Session(movementType: .squat, videoURL: videoURL, poseData: makePoseData())
        manager.addSession(session)
        let poseFile = sessionsDir().appendingPathComponent("Poses/\(session.id.uuidString).json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: poseFile.path))

        manager.deleteSession(session)
        XCTAssertFalse(FileManager.default.fileExists(atPath: poseFile.path))
    }

    // MARK: - Clips that can't be read

    func testClipComesBackOnceItsFileCanBeRead() throws {
        let sessions = try (0..<3).map { makeSession(videoURL: try makeVideoFile(named: "squat_unreadable_\($0).mov")) }
        let manager = SessionManager()
        manager.addSession(sessions[0])
        manager.addSession(sessions[1])
        let file = sessionsDir().appendingPathComponent("\(sessions[0].id.uuidString).json")
        let good = try Data(contentsOf: file)

        try Data("{".utf8).write(to: file)
        SessionManager().addSession(sessions[2])
        try good.write(to: file)

        XCTAssertEqual(Set(SessionManager().sessions.map(\.id)), Set(sessions.map(\.id)))
        XCTAssertEqual(SessionManager().sessions.count, 3, "No clip may be listed twice")
    }

    func testDeleteAllDataRemovesWhatIsNotInTheList() throws {
        let listed = Session(movementType: .squat, videoURL: try makeVideoFile(named: "squat_1.5.mov"), poseData: makePoseData())
        let unreadable = Session(movementType: .squat, videoURL: try makeVideoFile(named: "imported_unreadable.mp4"), poseData: makePoseData())
        let orphan = try makeVideoFile(named: "running_2.5.mov")
        let other = try makeVideoFile(named: "someone_elses.txt")
        let first = SessionManager()
        first.addSession(listed)
        first.addSession(unreadable)
        try Data("{".utf8).write(to: sessionsDir().appendingPathComponent("\(unreadable.id.uuidString).json"))

        let manager = SessionManager()
        XCTAssertEqual(manager.sessions.map(\.id), [listed.id])
        manager.deleteAllData()

        for url in [listed.videoURL, unreadable.videoURL, orphan] {
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), url.lastPathComponent)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path), "Only videos are deleted")
        let poses = sessionsDir().appendingPathComponent("Poses")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: poses.path), [])
        XCTAssertEqual(SessionManager().sessions.count, 0)
    }

    // MARK: - End-to-end persistence

    func testSessionSurvivesReloadWithResolvedVideoURL() throws {
        let videoURL = try makeVideoFile(named: "round_trip.mov")
        let manager = SessionManager()
        let session = makeSession(videoURL: videoURL)
        manager.addSession(session)

        let reloaded = SessionManager()
        let loaded = reloaded.sessions.first { $0.id == session.id }
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.videoURL.standardizedFileURL, videoURL.standardizedFileURL)
    }
}

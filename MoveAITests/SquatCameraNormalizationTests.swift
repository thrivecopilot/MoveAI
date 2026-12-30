import XCTest
import CoreGraphics
@testable import MoveAI

/// Runs the squat analyzer with camera normalization on (as the app does) over
/// pose data from real handheld clips. Before normalization these clips were
/// scored with the wrong rep count, view or depth; see `PoseNormalizer`.
@MainActor
final class SquatCameraNormalizationTests: XCTestCase {

    private struct Fixture: Decodable {
        struct Frame: Decodable {
            let t: Double
            let k: [String: [Double]]
        }
        let width: Double
        let height: Double
        let frames: [Frame]
    }

    /// Vision reports these joints only (no heels or toes).
    private static let visionJoints: Set<String> = [
        "nose", "leftEye", "rightEye", "leftEar", "rightEar", "neck",
        "leftShoulder", "rightShoulder", "leftElbow", "rightElbow", "leftWrist", "rightWrist",
        "leftHip", "rightHip", "root", "leftKnee", "rightKnee", "leftAnkle", "rightAnkle"
    ]

    private func load(_ name: String) throws -> (poses: [PoseDetectionResult], aspect: Double) {
        let url = MuayThaiLabeledFixtureRunner.testVideosDirectory()
            .appendingPathComponent("web_pose_fixtures")
            .appendingPathComponent("\(name).json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("Missing fixture \(url.path)")
        }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        let poses: [PoseDetectionResult] = fixture.frames.map { frame in
            let timestamp = Date(timeIntervalSince1970: frame.t / 1000)
            let keypoints = frame.k.compactMap { jointName, values -> PoseKeypoint? in
                guard Self.visionJoints.contains(jointName), values.count == 3, values[2] > 0.1 else { return nil }
                return PoseKeypoint(
                    name: jointName,
                    position: CGPoint(x: values[0], y: values[1]),
                    confidence: Float(values[2]),
                    timestamp: timestamp
                )
            }
            // The app extracts at 30 fps; spread frame indices to match.
            let frameIndex = Int((frame.t / 1000 * 30).rounded())
            return PoseDetectionResult(keypoints: keypoints, frameIndex: frameIndex, timestamp: timestamp)
        }
        return (poses, fixture.width / fixture.height)
    }

    private func analyze(_ name: String) throws -> Result<SquatAnalysisResult, SquatAnalysisError> {
        let fixture = try load(name)
        return SquatAnalyzer.analyzeFullSequence(fixture.poses, videoAspect: fixture.aspect)
    }

    private func assertSquats(_ name: String, reps: Int, view: CameraAngle, file: StaticString = #filePath, line: UInt = #line) throws {
        switch try analyze(name) {
        case .failure(let error):
            XCTFail("\(name): analysis failed: \(error.primaryMessage)", file: file, line: line)
        case .success(let result):
            XCTAssertEqual(result.reps.count, reps, "\(name): rep count", file: file, line: line)
            XCTAssertEqual(result.reps.filter { $0.isFullRep }.count, reps, "\(name): complete reps", file: file, line: line)
            XCTAssertEqual(result.cameraAngle, view, "\(name): view", file: file, line: line)
            XCTAssertFalse(AnalysisResult.hasCriticalCaptureFailure(in: result.feedback), "Usable squat clip should retain its score", file: file, line: line)
            XCTAssertTrue((0...100).contains(result.overallScore), "\(name): score in range", file: file, line: line)
        }
    }

    // Barbell front squats, handheld iPhone, 3 reps each.

    func testSideViewFindsThreeCompleteReps() throws {
        try assertSquats("front_squat_side", reps: 3, view: .side)
    }

    func testOneHiddenShoulderRepDoesNotPassLeanForTheSet() throws {
        let fixture = try load("front_squat_side")
        let baseline = try SquatAnalyzer.analyzeFullSequence(fixture.poses, videoAspect: fixture.aspect).get()
        XCTAssertEqual(baseline.checks?.leanCoverage, .init(judged: 3, total: 3))
        let first = try XCTUnwrap(baseline.reps.first)
        let masked = fixture.poses.map { pose in
            guard (first.startTime...first.endTime).contains(pose.timestamp.timeIntervalSince1970) else { return pose }
            return PoseDetectionResult(keypoints: pose.keypoints.filter { !$0.name.hasSuffix("Shoulder") },
                                       frameIndex: pose.frameIndex, timestamp: pose.timestamp)
        }
        let result = try SquatAnalyzer.analyzeFullSequence(masked, videoAspect: fixture.aspect).get()
        XCTAssertEqual(result.reps.count, 3)
        XCTAssertEqual(result.cameraAngle, .side)
        XCTAssertFalse(AnalysisResult.hasCriticalCaptureFailure(in: result.feedback))
        let checks = try XCTUnwrap(result.checks)
        XCTAssertFalse(checks.passed.contains(.squatForwardLean))
        XCTAssertTrue(checks.notJudged.contains(.squatForwardLean))
        XCTAssertEqual(checks.leanCoverage, .init(judged: 2, total: 3))
        XCTAssertEqual(FormFault.leanCoverageNote(checks), "Lean couldn't be judged in 1 of 3 reps.")

        // The tracker can return a position even when it barely sees the shoulder.
        // Supply a misleading horizontal torso for the first rep, below the confidence gate.
        let uncertain = fixture.poses.map { pose in
            guard (first.startTime...first.endTime).contains(pose.timestamp.timeIntervalSince1970) else { return pose }
            let joints = pose.keypoints.map { joint -> PoseKeypoint in
                guard joint.name.hasSuffix("Shoulder"),
                      let hip = pose.keypoints.first(where: { $0.name == joint.name.replacingOccurrences(of: "Shoulder", with: "Hip") }) else { return joint }
                return PoseKeypoint(name: joint.name, position: CGPoint(x: hip.position.x + 0.4, y: hip.position.y),
                                    confidence: 0.2, timestamp: pose.timestamp)
            }
            return PoseDetectionResult(keypoints: joints, frameIndex: pose.frameIndex, timestamp: pose.timestamp)
        }
        let noisy = try SquatAnalyzer.analyzeFullSequence(uncertain, videoAspect: fixture.aspect).get()
        XCTAssertEqual(noisy.checks?.leanCoverage, .init(judged: 2, total: 3))
        XCTAssertFalse(noisy.feedback.contains { $0.issueKind == .squatForwardLean && $0.repNumber == first.repNumber })

        // A fault in another rep stays a fault; the count still describes the hidden rep.
        let fault = FormFeedback(category: .posture, message: "", severity: .warning,
                                timestamp: 0, repNumber: result.reps[1].repNumber, issueKind: .squatForwardLean)
        let withFault = SquatAnalyzer.formChecks(
            feedback: [fault], reps: result.reps, cameraAngle: .side, depthReps: [], depthJudged: true,
            kneesJudged: [], leanReps: Set(result.reps.dropFirst().map(\.repNumber))
        )
        XCTAssertFalse(withFault.passed.contains(.squatForwardLean))
        XCTAssertFalse(withFault.notJudged.contains(.squatForwardLean))
        XCTAssertEqual(withFault.leanCoverage, checks.leanCoverage)
    }

    func testFrontViewFindsThreeRepsAndIgnoresTheReRack() throws {
        try assertSquats("front_squat_front", reps: 3, view: .front)
    }

    func testFrontViewDoesNotFlagDepth() throws {
        guard case .success(let result) = try analyze("front_squat_front") else {
            return XCTFail("front_squat_front: analysis failed")
        }
        XCTAssertFalse(result.feedback.contains { $0.issueKind == .squatDepthTooShallow }, "Depth is not judged from the front")
        XCTAssertEqual(result.overallScore, 100, accuracy: 0.001, "No depth penalty from the front")
    }

    func testPassedChecksAreOnlyThoseTheViewCanShow() throws {
        let depth: [MovementIssueKind] = [.squatDepthTooShallow, .squatIncompleteROM]
        for (name, passed, notJudged) in [
            ("front_squat_side", depth + [.squatForwardLean], [.squatKneeValgus]),
            ("front_squat_diagonal", depth + [.squatKneeValgus], [.squatForwardLean]),
            ("front_squat_front", [.squatKneeValgus], depth + [.squatForwardLean]),
        ] as [(String, [MovementIssueKind], [MovementIssueKind])] {
            guard case .success(let result) = try analyze(name) else { return XCTFail("\(name): analysis failed") }
            let faults = Set(result.feedback.filter { $0.severity == .warning || $0.severity == .critical }.compactMap(\.issueKind))
            XCTAssertEqual(Set(try XCTUnwrap(result.checks).passed), Set(passed).subtracting(faults), name)
            XCTAssertEqual(Set(try XCTUnwrap(result.checks).notJudged), Set(notJudged), name)
        }
    }

    func testDiagonalViewIgnoresTheWalkOutAndCameraMovement() throws {
        try assertSquats("front_squat_diagonal", reps: 3, view: .diagonal)
    }

    func testDiagonalViewAcceptsDiagonalCameraAndMatchesRepSummary() throws {
        guard case .success(let result) = try analyze("front_squat_diagonal") else {
            return XCTFail("front_squat_diagonal: analysis failed")
        }

        XCTAssertEqual(result.cameraAngle, .diagonal)
        XCTAssertTrue(result.depthJudged, "Diagonal squat view should evaluate depth by default")
        XCTAssertFalse(
            result.feedback.contains { $0.issueKind == .squatCameraAngleLimited },
            "Valid diagonal squat view should not emit camera-angle-limited fallback"
        )

        let summary = AnalysisSummaryBuilder.build(
            movementType: .squat,
            feedback: result.feedback,
            reps: result.reps,
            depthMetrics: result.depthMetrics,
            judgeDepth: result.depthJudged
        )
        XCTAssertEqual(summary?.totalUnits, 3)

        if let summary, summary.unitsNeedingAttention > 0 {
            let actionableWarnings = result.feedback.filter {
                ($0.severity == .warning || $0.severity == .critical) && $0.issueKind != .squatCameraAngleLimited
            }
            XCTAssertFalse(
                actionableWarnings.isEmpty,
                "Whenever reps need attention (\(summary.unitsNeedingAttention)), actionable form feedback must explain why (score=\(result.overallScore))"
            )
        }
    }

    func testPoorShoulderVisibilityWithholdsSquatScore() throws {
        let fixture = try load("front_squat_side")
        let cropped = fixture.poses.map { pose in
            PoseDetectionResult(keypoints: pose.keypoints.filter { !$0.name.hasSuffix("Shoulder") },
                                frameIndex: pose.frameIndex, timestamp: pose.timestamp)
        }
        guard case .success(let result) = SquatAnalyzer.analyzeFullSequence(cropped, videoAspect: fixture.aspect) else {
            return XCTFail("Expected countable reps with missing upper-body evidence")
        }
        XCTAssertFalse(result.reps.isEmpty)
        XCTAssertTrue(result.feedback.contains { $0.issueKind == .squatCaptureQualityLimited && $0.severity == .critical })
        XCTAssertNil(AnalysisResult(score: result.overallScore, feedback: result.feedback).reliableScore)
    }

    /// Ten frames per rep, near side only, which is enough for a side view.
    private func captureFinding(legs: [ClosedRange<Int>], shoulder: [ClosedRange<Int>], reps: Int) -> FormFeedback? {
        let poses = (0..<reps * 10).map { i -> PoseDetectionResult in
            var joints: [String] = []
            if legs.contains(where: { $0.contains(i) }) { joints += ["leftHip", "leftKnee", "leftAnkle"] }
            if shoulder.contains(where: { $0.contains(i) }) { joints.append("leftShoulder") }
            return PoseDetectionResult(
                keypoints: joints.map { PoseKeypoint(name: $0, position: .zero, confidence: 0.9) },
                frameIndex: i, timestamp: Date(timeIntervalSince1970: Double(i))
            )
        }
        let squats = (0..<reps).map { r in
            SquatRep(repNumber: r + 1, startFrame: r * 10, endFrame: r * 10 + 9, startTime: Double(r * 10),
                     endTime: Double(r * 10 + 9), isFullRep: true, bottomFrame: r * 10 + 5, bottomTime: Double(r * 10 + 5),
                     reachedDepth: true, returnedToStart: true)
        }
        return SquatAnalyzer.captureQualityFeedback(poses: poses, reps: squats, cameraAngle: .side)
    }

    func testOneRepWithUnreadableLegsWithholdsTheScore() {
        XCTAssertNil(captureFinding(legs: [0...29], shoulder: [0...29], reps: 3))
        XCTAssertNotNil(captureFinding(legs: [0...9, 15...29], shoulder: [0...29], reps: 3))
    }

    /// In side_view.mov a weight plate covers the shoulder for most of the first of three reps.
    func testShoulderHiddenInOneRepKeepsTheScore() {
        XCTAssertNil(captureFinding(legs: [0...29], shoulder: [8...29], reps: 3))
        XCTAssertNotNil(captureFinding(legs: [0...29], shoulder: [18...29], reps: 3))
    }

    // Muay Thai clips: nothing here is a squat.

    func testKickIsNotCountedAsASquat() throws {
        if case .success(let result) = try analyze("not_a_squat_kick") {
            XCTFail("Kick clip produced \(result.reps.count) squat reps")
        }
    }

    func testJabIsNotCountedAsASquat() throws {
        if case .success(let result) = try analyze("not_a_squat_jab") {
            XCTFail("Jab clip produced \(result.reps.count) squat reps")
        }
    }

    // Without a video shape the analyzer must behave exactly as before.

    func testWithoutVideoAspectNothingIsNormalized() throws {
        let fixture = try load("front_squat_front")
        guard case .success(let result) = SquatAnalyzer.analyzeFullSequence(fixture.poses) else {
            return XCTFail("front_squat_front: analysis failed without videoAspect")
        }
        // The un-normalized path counts the re-rack as a fourth rep.
        XCTAssertEqual(result.reps.count, 4)
    }

    // Hold the rep quality fixed and vary only how far the lifter descends.
    func testDeeperControlledRepsDoNotLosePointsForKneeFlexion() {
        let time = Date(timeIntervalSince1970: 0)
        let rep = SquatRep(repNumber: 1, startFrame: 0, endFrame: 0, startTime: 0, endTime: 0,
                           isFullRep: true, bottomFrame: 0, bottomTime: 0, reachedDepth: true, returnedToStart: true)
        let pose = PoseDetectionResult(keypoints: [], frameIndex: 0, timestamp: time)
        let cases: [(percentage: Double, atDepth: Bool, kneeAngle: Double, score: Double)] = [
            (85, false, 70, 95), (92, false, 62, 95),
            (100, true, 60, 100), (100, true, 55, 100), (100, true, 35, 100),
        ]
        for c in cases {
            let depth = DepthAnalysis(hipHeight: c.atDepth ? 0.4 : 0.6, kneeHeight: 0.5, isAtDepth: c.atDepth,
                                      depthPercentage: c.percentage, timestamp: time, repNumber: 1)
            let knee = KneeAnalysis(leftAngle: c.kneeAngle, rightAngle: c.kneeAngle, minAngle: c.kneeAngle,
                                    maxAngle: c.kneeAngle, averageAngle: c.kneeAngle, kneeValgus: 1,
                                    hasValgus: false, timestamp: time, repNumber: 1)
            let score = SquatAnalyzer.calculateOverallScore(reps: [rep], depthMetrics: [depth], kneeMetrics: [knee])
            XCTAssertEqual(score, c.score, "knee angle: \(c.kneeAngle)")
            let feedback = SquatAnalyzer.generateFeedback(
                poses: [pose], smoothedHeights: [depth.hipHeight], phases: [], reps: [rep],
                depthMetrics: [depth], kneeMetrics: [knee], worstDepth: depth, worstKnee: knee, startTime: time,
                camera: (.side, 1, 0, 1), segmentLengths: nil
            )
            XCTAssertEqual(feedback.contains { $0.issueKind == .squatDepthTooShallow && $0.severity == .warning },
                           !c.atDepth)
            // The same flexion must not cost points from a view where depth isn't judged.
            XCTAssertEqual(SquatAnalyzer.calculateOverallScore(reps: [rep], depthMetrics: [depth],
                                                              kneeMetrics: [knee], judgeDepth: false), 100)
            // A valgus finding still costs 20 points independently of flexion.
            XCTAssertEqual(SquatAnalyzer.calculateOverallScore(reps: [rep], depthMetrics: [depth],
                                                              kneeMetrics: [knee], valgusReps: [1]), c.score - 20)
        }
    }

    // MARK: - Normalizer

    func testNormalizerMakesAnglesTrueOnPortraitVideo() {
        // A lifter leaning 45° in a 9:16 picture: the shoulder is as far forward
        // of the hip as it is above it, in true distance.
        let aspect = 9.0 / 16.0
        func keypoint(_ name: String, _ x: Double, _ y: Double) -> PoseKeypoint {
            // x is given in true units (fractions of the picture's height) and
            // stored as Vision would report it (fractions of its width).
            PoseKeypoint(name: name, position: CGPoint(x: x / aspect, y: y), confidence: 0.9)
        }
        let pose = PoseDetectionResult(keypoints: [
            keypoint("leftAnkle", 0.20, 0.10), keypoint("rightAnkle", 0.20, 0.10),
            keypoint("leftKnee", 0.20, 0.30), keypoint("rightKnee", 0.20, 0.30),
            keypoint("leftHip", 0.20, 0.50), keypoint("rightHip", 0.20, 0.50),
            keypoint("leftShoulder", 0.40, 0.70), keypoint("rightShoulder", 0.40, 0.70)
        ], frameIndex: 0)

        let normalized = PoseNormalizer.normalize([pose], aspect: aspect)
        XCTAssertEqual(normalized.count, 1)
        func position(_ name: String) -> CGPoint? { normalized[0].keypoints.first { $0.name == name }?.position }
        guard let hip = position("leftHip"), let shoulder = position("leftShoulder"),
              let knee = position("leftKnee"), let ankle = position("leftAnkle") else {
            return XCTFail("Normalized pose is missing joints")
        }
        XCTAssertEqual(Double(shoulder.x - hip.x), Double(shoulder.y - hip.y), accuracy: 1e-6, "45° lean stays 45°")
        XCTAssertEqual(Double(hypot(knee.x - ankle.x, knee.y - ankle.y)), PoseNormalizer.shinRef, accuracy: 1e-6, "Shin is the unit of length")
        XCTAssertEqual(Double(ankle.y), PoseNormalizer.anchorY, accuracy: 1e-6, "Feet sit at the anchor")
    }

    /// Synthetic front projections: flexion goes into the image plane, so a
    /// genuine hip drop does not necessarily produce an acute 2-D knee angle.
    private func frontalSet(stepping: Bool = false) -> [PoseDetectionResult] {
        (0..<385).map { i in
            let phase = Double(max(0, min(i - 12, 360))) / 60
            let d = (1 - cos(2 * .pi * phase)) / 2
            let time = Date(timeIntervalSince1970: Double(i) / 30)
            var points: [PoseKeypoint] = []
            func add(_ name: String, _ x: Double, _ y: Double) {
                points.append(PoseKeypoint(name: name, position: CGPoint(x: x, y: y), confidence: 0.95, timestamp: time))
            }
            for (side, sign) in [("left", -1.0), ("right", 1.0)] {
                let step = stepping && side == "right" ? 0.07 * d : 0
                let x = 0.5 + sign * 0.10 + step
                add(side + "Ankle", x, 0.15 + step)
                add(side + "Knee", x, 0.35 - 0.015 * d + step)
                add(side + "Hip", x, 0.55 - 0.13 * d)
                add(side + "Shoulder", 0.5 + sign * 0.14, 0.78 - 0.13 * d)
            }
            return PoseDetectionResult(keypoints: points, frameIndex: i, timestamp: time)
        }
    }

    func testCroppedShallowFrontSetCountsOnlyCompleteCycles() {
        let poses = frontalSet()
        for (cut, expected) in [(0, 6), (12, 6), (27, 5), (42, 5), (57, 5)] {
            guard case .success(let result) = SquatAnalyzer.analyzeFullSequence(Array(poses.dropFirst(cut)), videoAspect: 1) else {
                return XCTFail("No result for crop at frame \(cut)")
            }
            XCTAssertEqual(result.cameraAngle, .front)
            XCTAssertFalse(result.depthJudged)
            XCTAssertEqual(result.reps.count, expected, "Crop at frame \(cut)")
            XCTAssertEqual(result.reps.filter { $0.isFullRep }.count, expected)
        }
    }

    func testSmallDipOnTheWayUpDoesNotCutARepShort() {
        // The rep ends in a small dip, 75% of the way up. What the hips do next decides.
        func standsUp(_ after: [Double]) -> Bool? {
            let heights = ([2, 1.5, 1, 1.4, 1.75] + after).map { $0 * PoseNormalizer.shinRef }
            let time = { (frame: Int) in Date(timeIntervalSince1970: Double(frame) / 10) }
            let bentLeg = ["leftHip": CGPoint(x: 0, y: 1), "leftKnee": CGPoint(x: 1, y: 1), "leftAnkle": CGPoint(x: 1, y: 0)]
            let poses = heights.indices.map { frame in
                PoseDetectionResult(keypoints: bentLeg.map { PoseKeypoint(name: $0.key, position: $0.value, confidence: 1, timestamp: time(frame)) },
                                    frameIndex: frame, timestamp: time(frame))
            }
            let rep = SquatRep(repNumber: 1, startFrame: 0, endFrame: 4, startTime: 0, endTime: 0.4, isFullRep: false,
                               bottomFrame: 2, bottomTime: 0.2, reachedDepth: true, returnedToStart: false)
            return SquatRepFilter.keepSquatReps([rep], poses: poses, smoothedHeights: heights).first?.isFullRep
        }

        XCTAssertEqual(standsUp([1.72, 1.8, 1.9]), true, "keeps rising after a small dip")
        XCTAssertEqual(standsUp([1.72, 1.7, 1.7]), false, "stays at 75%")
        XCTAssertEqual(standsUp([1.6, 1.2, 1.5, 1.95]), false, "goes down again first")
        XCTAssertEqual(standsUp(Array(repeating: 1.75, count: 10) + [1.95]), false, "stands up only later")
    }

    func testFrontBendFallbackRejectsStepping() {
        if case .success(let result) = SquatAnalyzer.analyzeFullSequence(frontalSet(stepping: true), videoAspect: 1) {
            XCTFail("Moving feet were counted as \(result.reps.count) squats")
        }
    }

    func testMirroredSidePoseFixtureCountsThreeCompleteReps() throws {
        let fixture = try load("front_squat_side")
        let mirrored = fixture.poses.map { pose in
            let points = pose.keypoints.map { p in
                PoseKeypoint(name: p.name, position: CGPoint(x: 1 - p.position.x, y: p.position.y),
                             confidence: p.confidence, timestamp: p.timestamp)
            }
            return PoseDetectionResult(keypoints: points, frameIndex: pose.frameIndex, timestamp: pose.timestamp)
        }
        guard case .success(let r) = SquatAnalyzer.analyzeFullSequence(mirrored, videoAspect: fixture.aspect) else {
            return XCTFail("Mirrored side pose fixture failed")
        }
        XCTAssertEqual(r.reps.count, 3)
        XCTAssertEqual(r.reps.filter { $0.isFullRep }.count, 3)
    }

    func testDisplayAspectRatioAccountsForRotation() {
        let landscape = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(VideoProcessingHelpers.displayAspectRatio(naturalSize: landscape, preferredTransform: .identity) ?? 0, 16.0 / 9.0, accuracy: 1e-9)
        let quarterTurn = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        XCTAssertEqual(VideoProcessingHelpers.displayAspectRatio(naturalSize: landscape, preferredTransform: quarterTurn) ?? 0, 9.0 / 16.0, accuracy: 1e-9)
        XCTAssertNil(VideoProcessingHelpers.displayAspectRatio(naturalSize: .zero, preferredTransform: .identity))
    }
}

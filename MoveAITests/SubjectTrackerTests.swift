import XCTest
@testable import MoveAI

final class SubjectTrackerTests: XCTestCase {
    private let aspectRatio = 9.0 / 16.0
    private let frameRate = 30.0

    // Offsets from the hips, as a fraction of body height, y up.
    private static let figure: [(BodyJoint, Double, Double)] = [
        (.nose, 0.04, 0.45), (.neck, 0, 0.36),
        (.leftShoulder, -0.03, 0.34), (.rightShoulder, 0.05, 0.34),
        (.leftElbow, 0.08, 0.2), (.rightElbow, 0.14, 0.2),
        (.leftWrist, 0.16, 0.3), (.rightWrist, 0.2, 0.3),
        (.leftHip, -0.02, 0), (.root, 0, 0), (.rightHip, 0.03, 0),
        (.leftKnee, 0.05, -0.24), (.rightKnee, 0.08, -0.24),
        (.leftAnkle, -0.02, -0.48), (.rightAnkle, 0.02, -0.48)
    ]
    private static let legs: Set<BodyJoint> = [.leftHip, .root, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]

    /// A made-up person whose hips are at `x`, `y` (0 to 1).
    private func person(
        x: Double, y: Double = 0.5, height: Double, confidence: Float = 0.8, only visible: Set<BodyJoint>? = nil
    ) -> [PoseKeypoint] {
        Self.figure.filter { visible?.contains($0.0) ?? true }.map { joint, dx, dy in
            PoseKeypoint(
                name: joint.rawValue,
                position: CGPoint(x: x + dx * height / aspectRatio, y: y + dy * height),
                confidence: confidence
            )
        }
    }

    private func track(_ frames: [[[PoseKeypoint]]]) -> [[PoseKeypoint]] {
        SubjectTracker.mainSubject(in: frames, aspectRatio: aspectRatio, frameRate: frameRate)
    }

    // MARK: - Whole clip

    func testBackgroundPersonListedFirstIsNotFollowed() {
        let lifters = (0..<90).map { person(x: 0.4, y: 0.5 - 0.1 * sin(Double($0) / 15), height: 0.7) }
        let frames = lifters.map { [person(x: 0.75, height: 0.2), $0] }
        XCTAssertEqual(track(frames), lifters)
    }

    func testHalfHiddenLifterIsFollowedInsteadOfAWholePersonBehind() {
        // A plate covers the upper body for the first second.
        let lifters = (0..<150).map { person(x: 0.4, height: 0.7, confidence: $0 < 30 ? 0.35 : 0.7, only: $0 < 30 ? Self.legs : nil) }
        let frames = lifters.map { [person(x: 0.65, height: 0.2), $0] }
        XCTAssertEqual(track(frames), lifters)
    }

    func testLifterHiddenAtTheStartLeavesThoseFramesEmpty() {
        let lifter = person(x: 0.4, height: 0.7)
        let other = person(x: 0.7, height: 0.2)
        let result = track((0..<120).map { $0 < 40 ? [other] : [other, lifter] })
        XCTAssertTrue(result[..<40].allSatisfy(\.isEmpty))
        XCTAssertTrue(result[40...].allSatisfy { $0 == lifter })
    }

    func testLifterIsPickedUpAgainAfterALongGap() {
        let lifter = person(x: 0.4, height: 0.7)
        let other = person(x: 0.7, height: 0.2)
        let hidden = 50..<100
        let result = track((0..<150).map { hidden.contains($0) ? [other] : [other, lifter] })
        for (frame, keypoints) in result.enumerated() {
            XCTAssertEqual(keypoints, hidden.contains(frame) ? [] : lifter, "frame \(frame)")
        }
    }

    func testTwoPeopleCrossingAreNotSwapped() {
        // The smaller person walks past behind; the list order flips half way.
        let lifters = (0..<90).map { person(x: 0.5 + 0.02 * sin(Double($0) / 10), height: 0.7) }
        let frames = lifters.enumerated().map { index, lifter in
            let walker = person(x: 0.1 + 0.8 * Double(index) / 89, height: 0.4)
            return index < 45 ? [walker, lifter] : [lifter, walker]
        }
        XCTAssertEqual(track(frames), lifters)
    }

    func testBodyMixedFromTwoPeopleDoesNotStealTheTrack() {
        let lifter = person(x: 0.4, height: 0.7, only: Self.legs)
        let other = person(x: 0.75, height: 0.2)
        // One frame where a joint of the lifter is attached to the other person.
        let mixed = other.map { $0.name == BodyJoint.root.rawValue ? lifter.first { $0.name == BodyJoint.root.rawValue }! : $0 }
        let result = track((0..<90).map { $0 == 45 ? [mixed] : [other, lifter] })
        for (frame, keypoints) in result.enumerated() {
            XCTAssertEqual(keypoints, frame == 45 ? [] : lifter, "frame \(frame)")
        }
    }

    func testOnePersonIsUnchanged() {
        // Swinging hands, left and right swapped now and then, and a few empty frames.
        let frames = (0..<120).map { index -> [[PoseKeypoint]] in
            guard !(60..<64).contains(index) else { return [] }
            return [person(x: 0.5, y: 0.5 - 0.12 * abs(sin(Double(index) / 12)), height: 0.7).map { keypoint in
                var name = keypoint.name
                var position = keypoint.position
                if name.hasSuffix("Wrist") { position.x += 0.25 * abs(sin(Double(index))) }
                if index % 7 == 0 {
                    if name.hasPrefix("left") { name = "right" + name.dropFirst(4) }
                    else if name.hasPrefix("right") { name = "left" + name.dropFirst(5) }
                }
                return PoseKeypoint(name: name, position: position, confidence: keypoint.confidence)
            }]
        }
        XCTAssertEqual(track(frames), frames.map { $0.first ?? [] })
    }

    func testLifterReportedAsTwoHalvesForOneFrameIsStillOnePerson() {
        // Vision cuts the body in two at frame 75. The upper body fits the frame before best and the
        // legs the frame after, so each half carries on as a track of its own.
        let upperBody = Set(Self.figure.map(\.0)).subtracting(Self.legs)
        let before = person(x: 0.4, y: 0.5, height: 0.7), after = person(x: 0.4, y: 0.47, height: 0.7)
        let halves = [person(x: 0.4, y: 0.5, height: 0.7, only: upperBody), person(x: 0.4, y: 0.47, height: 0.7, only: Self.legs)]
        let other = person(x: 0.75, height: 0.2)
        let result = track((0..<150).map { $0 == 75 ? [other] + halves : [other, $0 < 75 ? before : after] })
        for (frame, keypoints) in result.enumerated() where frame != 75 {
            XCTAssertEqual(keypoints, frame < 75 ? before : after, "frame \(frame)")
        }
        XCTAssertTrue(halves.contains(result[75]))
    }

    func testTwoPeopleOverlappingForAMomentStayApart() {
        // Someone stands right behind the lifter's spot and leaves just after the lifter comes in.
        let lifter = person(x: 0.4, height: 0.7), other = person(x: 0.48, height: 0.6)
        let result = track((0..<150).map { $0 < 60 ? [other] : $0 < 63 ? [other, lifter] : [lifter] })
        XCTAssertTrue(result[..<60].allSatisfy(\.isEmpty))
        XCTAssertTrue(result[60...].allSatisfy { $0 == lifter })
    }

    func testUpperBodyAndLegsOfTwoPeopleStayApart() {
        // Each hides half of the other, and neither is ever seen whole.
        let upperBody = Set(Self.figure.map(\.0)).subtracting(Self.legs)
        let lifter = person(x: 0.4, height: 0.7, only: Self.legs)
        let other = person(x: 0.45, height: 0.5, only: upperBody)
        let result = track((0..<150).map { $0 < 60 ? [other] : $0 < 63 ? [other, lifter] : [lifter] })
        XCTAssertTrue(result[..<60].allSatisfy(\.isEmpty))
        XCTAssertTrue(result[60...].allSatisfy { $0 == lifter })
    }

    func testRunnerCrossingThePictureIsFollowed() {
        // Crosses in one second, past someone standing still.
        let runners = (0..<30).map { person(x: 0.05 + 0.9 * Double($0) / 29, height: 0.6) }
        let frames = runners.map { [person(x: 0.6, height: 0.25), $0] }
        XCTAssertEqual(track(frames), runners)
    }

    func testNobodyInThePicture() {
        XCTAssertEqual(track([[], []]), [[], []])
        XCTAssertEqual(track([]), [])
    }

    // MARK: - While recording

    private func pick(_ tracker: inout LiveSubjectTracker, _ people: [[PoseKeypoint]], frame: Int) -> Int? {
        tracker.pick(from: people, aspectRatio: aspectRatio, at: Double(frame) / frameRate)
    }

    func testLiveStartsWithTheLargestPersonAndStays() {
        var tracker = LiveSubjectTracker()
        let lifter = person(x: 0.4, height: 0.6), other = person(x: 0.75, height: 0.5)
        XCTAssertEqual(pick(&tracker, [other, lifter], frame: 0), 1)
        // Half hidden now, so the other person looks larger, but not clearly.
        let legs = person(x: 0.4, height: 0.6, only: Self.legs)
        for frame in 1..<60 {
            XCTAssertEqual(pick(&tracker, [other, legs], frame: frame), 1, "frame \(frame)")
        }
    }

    func testLiveSwitchesOnlyAfterThePersonIsGoneForASecond() {
        var tracker = LiveSubjectTracker()
        let lifter = person(x: 0.4, height: 0.6), other = person(x: 0.8, height: 0.3)
        XCTAssertEqual(pick(&tracker, [other, lifter], frame: 0), 1)
        for frame in 1...30 {
            XCTAssertNil(pick(&tracker, [other], frame: frame), "frame \(frame)")
        }
        XCTAssertEqual(pick(&tracker, [other], frame: 32), 0)
    }

    func testLiveIgnoresSomeoneLargerPassingButSwitchesIfTheyStay() {
        var tracker = LiveSubjectTracker()
        let first = person(x: 0.3, height: 0.3), larger = person(x: 0.7, height: 0.7)
        XCTAssertEqual(pick(&tracker, [first], frame: 0), 0)
        for frame in 1..<10 {
            XCTAssertEqual(pick(&tracker, [larger, first], frame: frame), 1, "frame \(frame)")
        }
        XCTAssertEqual(pick(&tracker, [first], frame: 10), 0)
        for frame in 11..<26 {
            XCTAssertEqual(pick(&tracker, [larger, first], frame: frame), 1, "frame \(frame)")
        }
        XCTAssertEqual(pick(&tracker, [larger, first], frame: 27), 0)
    }
}

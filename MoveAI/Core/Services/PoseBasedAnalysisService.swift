//
//  PoseBasedAnalysisService.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
import CoreGraphics
import AVFoundation

/// Analysis service that uses pose detection data to analyze movements
class PoseBasedAnalysisService: AnalysisServiceProtocol {

    func analyzeMovement(_ recording: MovementRecording) async throws -> AnalysisResult {
        // Check if we have pose data
        guard let poseData = recording.poseData, !poseData.isEmpty else {
            throw AnalysisError.noPoseData
        }

        // Route to appropriate analyzer based on movement type
        switch recording.movementType {
        case .squat:
            // The video's shape turns on camera normalization in the squat analyzer.
            // If it can't be read, the analyzer falls back to picture coordinates.
            let videoAspect = await VideoProcessingHelpers.displayAspectRatio(of: AVURLAsset(url: recording.videoURL))
            return try analyzeSquat(recording: recording, poseData: poseData, videoAspect: videoAspect)
        case .deadlift:
            // TODO: Implement deadlift analysis
            throw AnalysisError.notImplemented
        case .benchPress:
            // TODO: Implement bench press analysis
            throw AnalysisError.notImplemented
        case .running:
            let videoAspect = await VideoProcessingHelpers.displayAspectRatio(of: AVURLAsset(url: recording.videoURL))
            return try analyzeRunning(recording: recording, poseData: poseData, videoAspect: videoAspect)
        case .muayThai:
            let videoAspect = await VideoProcessingHelpers.displayAspectRatio(of: AVURLAsset(url: recording.videoURL))
            return try analyzeMuayThai(recording: recording, poseData: poseData, videoAspect: videoAspect)
        }
    }

    // MARK: - Squat Analysis

    private func analyzeSquat(recording: MovementRecording, poseData: [PoseDetectionResult], videoAspect: Double? = nil) throws -> AnalysisResult {
        // Use SquatAnalyzer to analyze the full sequence
        let result = SquatAnalyzer.analyzeFullSequence(poseData, videoAspect: videoAspect)

        switch result {
        case .success(let analysisResult):
            // Convert SquatAnalysisResult to AnalysisResult
            let feedback = analysisResult.feedback
            let score = analysisResult.overallScore
            let reps = analysisResult.reps
            let depthMetrics = analysisResult.depthMetrics
            let summary = AnalysisSummaryBuilder.build(
                movementType: recording.movementType,
                feedback: feedback,
                reps: reps,
                depthMetrics: depthMetrics,
                judgeDepth: analysisResult.depthJudged
            )

            return AnalysisResult(
                score: score,
                feedback: feedback,
                reps: reps,
                depthMetrics: depthMetrics,
                analysisSummary: summary,
                cameraAngle: analysisResult.cameraAngle,
                checks: analysisResult.checks
            )

        case .failure(let error):
            // Convert SquatAnalysisError to AnalysisError
            throw convertSquatError(error)
        }
    }

    // MARK: - Muay Thai Analysis

    private func analyzeMuayThai(recording: MovementRecording, poseData: [PoseDetectionResult], videoAspect: Double?) throws -> AnalysisResult {
        if ProcessInfo.processInfo.environment["MOVEAI_ENABLE_MUAY_THAI_ANALYZER"] == "0" {
            throw AnalysisError.muayThaiAnalysisDisabled
        }

        MuayThaiDebug.log("PoseBasedAnalysisService.analyzeMuayThai: poses=\(poseData.count) selectedTechnique=\(recording.technique?.rawValue ?? "nil") selectedStance=\(recording.fightStance?.rawValue ?? "nil") comboEnabled=\(ProcessInfo.processInfo.environment["MOVEAI_ENABLE_MUAY_THAI_COMBO_ANALYZER"] != "0")")

        let poseData = MuayThaiAnalyzer.enlargedIfFarAway(poseData)

        if let technique = recording.technique {
            MuayThaiDebug.log("PoseBasedAnalysisService: using explicit technique=\(technique.rawValue)")
            return MuayThaiAnalyzer.analyze(
                poses: poseData,
                technique: technique,
                fightStance: recording.fightStance,
                aspect: videoAspect
            )
        }

        let comboAnalyzerEnabled = ProcessInfo.processInfo.environment["MOVEAI_ENABLE_MUAY_THAI_COMBO_ANALYZER"] != "0"
        if comboAnalyzerEnabled,
           let comboDetection = MuayThaiComboDetector.detect(poses: poseData, preferredStance: recording.fightStance, aspect: videoAspect),
           !comboDetection.attempts.isEmpty {
            let summary = comboDetection.attempts.map { attempt in "\(attempt.technique.rawValue):\(MuayThaiDebug.format(attempt.confidence))" }.joined(separator: ",")
            MuayThaiDebug.log("PoseBasedAnalysisService: combo auto-detect attempts=\(comboDetection.attempts.count) [\(summary)]")
            return MuayThaiAnalyzer.analyzeCombo(
                poses: poseData,
                comboDetection: comboDetection,
                aspect: videoAspect
            )
        }

        if let detection = MuayThaiTechniqueDetector.detect(poses: poseData, preferredStance: recording.fightStance) {
            MuayThaiDebug.log("PoseBasedAnalysisService: single-technique auto-detect=\(detection.technique.rawValue) confidence=\(MuayThaiDebug.format(detection.confidence)) attempts=\(detection.attemptsCount) inferredStance=\(detection.stanceResolution.stance.rawValue) stanceConfidence=\(MuayThaiDebug.format(detection.stanceResolution.confidence))")
            return MuayThaiAnalyzer.analyze(
                poses: poseData,
                technique: detection.technique,
                fightStance: recording.fightStance,
                detectedTechnique: detection.technique,
                detectionConfidence: detection.confidence,
                aspect: videoAspect
            )
        }

        if let fallback = MuayThaiTechniqueDetector.detectBestEffort(
            poses: poseData,
            preferredStance: recording.fightStance
        ) {
            MuayThaiDebug.log(
                "PoseBasedAnalysisService: best-effort auto-detect=\(fallback.technique.rawValue) confidence=\(MuayThaiDebug.format(fallback.confidence)) attempts=\(fallback.attemptsCount) inferredStance=\(fallback.stanceResolution.stance.rawValue) stanceConfidence=\(MuayThaiDebug.format(fallback.stanceResolution.confidence))"
            )
            return MuayThaiAnalyzer.analyze(
                poses: poseData,
                technique: fallback.technique,
                fightStance: recording.fightStance,
                detectedTechnique: fallback.technique,
                detectionConfidence: fallback.confidence,
                aspect: videoAspect
            )
        }

        MuayThaiDebug.log("PoseBasedAnalysisService: auto-detect failed (no confident technique)")
        throw AnalysisError.muayThaiTechniqueAutoDetectionFailed(confidence: nil)
    }

    // MARK: - Running Analysis (v1 heuristic)

    func analyzeRunning(recording: MovementRecording, poseData: [PoseDetectionResult], videoAspect: Double?) throws -> AnalysisResult {
        let validFrames = Self.trueShape(poseData.filter { !$0.keypoints.isEmpty }, videoAspect: videoAspect)
        let totalFrames = poseData.count
        let nonEmptyRatio = totalFrames > 0 ? Double(validFrames.count) / Double(totalFrames) : 0

        func limitedCapture(checks: FormChecks? = nil) -> AnalysisResult {
            let feedback = [FormFeedback(
                category: .safety,
                message: "Running capture quality limited: full-body visibility was not consistent enough for confident gait checks.",
                severity: .critical,
                timestamp: 0,
                issueKind: .runningCaptureQualityLimited
            )]
            let summary = AnalysisSummaryBuilder.build(
                movementType: recording.movementType, feedback: feedback, reps: nil, depthMetrics: nil
            )
            return AnalysisResult(score: 62, feedback: feedback, analysisSummary: summary, checks: checks)
        }

        if validFrames.count < 45 || nonEmptyRatio < 0.6 {
            return limitedCapture()
        }

        var feedback: [FormFeedback] = []
        let cadence = estimateCadenceSpm(validFrames)
        if let cadence, cadence < 158 {
            feedback.append(
                FormFeedback(
                    category: .tempo,
                    message: "Running cadence is low for this clip; step turnover can be quicker.",
                    severity: .warning,
                    timestamp: averageTimestamp(validFrames),
                    issueKind: .runningLowCadence,
                    metrics: [FeedbackMetric(kind: .runningCadenceSpm, value: cadence, unit: .count)]
                )
            )
        }

        if let torsoLean = averageTorsoLeanDegrees(validFrames), torsoLean > 20 {
            feedback.append(
                FormFeedback(
                    category: .posture,
                    message: "Forward lean is elevated during running.",
                    severity: .warning,
                    timestamp: averageTimestamp(validFrames),
                    issueKind: .runningExcessiveForwardLean,
                    metrics: [FeedbackMetric(kind: .runningTorsoLeanDegrees, value: torsoLean, unit: .degrees)]
                )
            )
        }

        if let verticalOsc = verticalOscillationRatio(validFrames), verticalOsc > 0.075 {
            feedback.append(
                FormFeedback(
                    category: .stability,
                    message: "Vertical oscillation is high (too much bounce).",
                    severity: .warning,
                    timestamp: averageTimestamp(validFrames),
                    issueKind: .runningExcessiveVerticalOscillation,
                    metrics: [FeedbackMetric(kind: .runningVerticalOscillationRatio, value: verticalOsc, unit: .ratio)]
                )
            )
        }

        if let strideSymmetry = strideSymmetryRatio(validFrames), strideSymmetry < 0.86 {
            feedback.append(
                FormFeedback(
                    category: .stability,
                    message: "Stride asymmetry detected between left and right sides.",
                    severity: .warning,
                    timestamp: averageTimestamp(validFrames),
                    issueKind: .runningAsymmetricStride,
                    metrics: [FeedbackMetric(kind: .runningStrideSymmetryRatio, value: strideSymmetry, unit: .ratio)]
                )
            )
        }

        if let overstride = overstrideRatio(validFrames), overstride > 1.45 {
            feedback.append(
                FormFeedback(
                    category: .rangeOfMotion,
                    message: "Overstriding detected: foot strike is landing too far ahead.",
                    severity: .warning,
                    timestamp: averageTimestamp(validFrames),
                    issueKind: .runningOverstriding,
                    metrics: [FeedbackMetric(kind: .runningOverstrideRatio, value: overstride, unit: .ratio)]
                )
            )
        }

        var checks = FormChecks()
        let measured: [(kind: MovementIssueKind, value: Double?)] = [
            (.runningLowCadence, cadence),
            (.runningExcessiveForwardLean, averageTorsoLeanDegrees(validFrames)),
            (.runningExcessiveVerticalOscillation, verticalOscillationRatio(validFrames)),
            (.runningAsymmetricStride, strideSymmetryRatio(validFrames)),
            (.runningOverstriding, overstrideRatio(validFrames)),
        ]
        for (kind, value) in measured where !feedback.contains(where: { $0.issueKind == kind }) {
            if value == nil { checks.notJudged.append(kind) } else { checks.passed.append(kind) }
        }

        // Some landmarks can be visible throughout without supporting any gait metric.
        guard measured.contains(where: { $0.value != nil }) else {
            return limitedCapture(checks: checks)
        }

        if feedback.isEmpty {
            feedback.append(
                FormFeedback(
                    category: .posture,
                    message: "Running form looked stable in this clip.",
                    severity: .good,
                    timestamp: averageTimestamp(validFrames)
                )
            )
        }

        let warningCount = feedback.filter { $0.severity == .warning || $0.severity == .critical }.count
        let score = max(55.0, 100.0 - Double(warningCount * 12))
        let summary = AnalysisSummaryBuilder.build(
            movementType: recording.movementType,
            feedback: feedback,
            reps: nil,
            depthMetrics: nil
        )

        return AnalysisResult(score: score, feedback: feedback, analysisSummary: summary, checks: checks)
    }

    /// Joint positions count from 0 to 1 across the picture and from 0 to 1 up it, so in any video
    /// that isn't square, angles and distances come out wrong. This gives both the same length.
    private static func trueShape(_ poses: [PoseDetectionResult], videoAspect: Double?) -> [PoseDetectionResult] {
        guard let videoAspect, videoAspect > 0 else { return poses }
        return poses.map { pose in
            PoseDetectionResult(
                keypoints: pose.keypoints.map {
                    PoseKeypoint(
                        name: $0.name,
                        position: CGPoint(x: $0.position.x * videoAspect, y: $0.position.y),
                        confidence: $0.confidence,
                        timestamp: $0.timestamp
                    )
                },
                frameIndex: pose.frameIndex,
                timestamp: pose.timestamp
            )
        }
    }

    private func averageTimestamp(_ poses: [PoseDetectionResult]) -> TimeInterval {
        guard !poses.isEmpty else { return 0 }
        let total = poses.reduce(0.0) { partial, pose in
            partial + pose.timestamp.timeIntervalSince1970
        }
        return total / Double(poses.count)
    }

    /// Left ankle minus right ankle in one frame, in units of picture height.
    private struct FootGap {
        let time: TimeInterval
        let offset: SIMD2<Double>
    }

    /// Steps per minute, from how often the feet pass each other seen from the side.
    ///
    /// Only steps that were watched from one pass to the next count, so time when the feet were
    /// hidden doesn't slow the runner down. From in front or behind the feet hardly pass each
    /// other, and the cadence is not judged.
    private func estimateCadenceSpm(_ poses: [PoseDetectionResult]) -> Double? {
        guard let leg = medianLegLength(poses), leg > 0 else { return nil }
        // The feet must open this far on both sides of a pass, or it is only jitter.
        let openStep = 0.25 * leg

        var steps: [TimeInterval] = []
        var (framesSeen, framesOpen) = (0, 0)
        // Body tracking sometimes puts both ankles on the same foot. That says nothing about where
        // the other one is, so those frames count as hidden.
        for span in footGaps(poses, closest: 0.06 * leg) where span.count >= 8 {
            framesSeen += span.count
            framesOpen += span.filter { abs($0.offset.x) >= openStep }.count
            let gaps = withoutLabelSwaps(span)
            var side = 0
            var lastPass: TimeInterval?
            var pass: TimeInterval?
            for (previous, gap) in zip(gaps, gaps.dropFirst()) {
                let (from, to) = (previous.offset.x, gap.offset.x)
                if (from < 0) != (to < 0) {
                    pass = previous.time + (gap.time - previous.time) * from / (from - to)
                }
                guard abs(to) >= openStep else { continue }
                let newSide = to < 0 ? -1 : 1
                if side != 0, newSide != side, let pass {
                    if let lastPass { steps.append(pass - lastPass) }
                    lastPass = pass
                }
                side = newSide
            }
        }

        // A missed or extra pass makes one step look twice as long or half as long.
        guard let typical = median(steps), typical > 0 else { return nil }
        let clearSteps = steps.filter { $0 > typical / 1.5 && $0 < typical * 1.5 }
        // Side on, the feet are wide open most of the time. From behind they hardly ever are, and
        // a few passes that only look like steps are not a cadence.
        guard clearSteps.count >= 3, framesOpen * 3 >= framesSeen else { return nil }
        return mean(clearSteps).map { 60 / $0 }
    }

    /// The feet over time, split wherever they were out of sight for long enough to hide a step.
    private func footGaps(_ poses: [PoseDetectionResult], closest: Double) -> [[FootGap]] {
        // One leg hides the other for a moment in every step. That is shorter than a step.
        let longestBridgedGap: TimeInterval = 0.15
        var spans: [[FootGap]] = [[]]
        var previousIndex: Int?
        for pose in poses {
            let time = pose.timestamp.timeIntervalSince1970
            guard let left = keypoint(.leftAnkle, in: pose)?.position,
                  let right = keypoint(.rightAnkle, in: pose)?.position,
                  time.isFinite, left.x.isFinite, left.y.isFinite, right.x.isFinite, right.y.isFinite,
                  Double(distance(left, right)) >= closest else {
                previousIndex = nil
                continue
            }
            if let last = spans[spans.count - 1].last {
                let isNextFrame = previousIndex.map { pose.frameIndex > 0 && pose.frameIndex - 1 == $0 } ?? false
                if time <= last.time || (!isNextFrame && time - last.time > longestBridgedGap) { spans.append([]) }
            }
            spans[spans.count - 1].append(
                FootGap(time: time, offset: SIMD2(Double(left.x - right.x), Double(left.y - right.y)))
            )
            previousIndex = pose.frameIndex
        }
        return spans
    }

    /// Body tracking sometimes calls the left foot right and the right foot left for some frames,
    /// which turns the gap around. Feet move smoothly, so this picks, for the whole span at once,
    /// which frames to turn back so that the gap changes speed as little as possible.
    /// Which foot is really the left one stays unknown, and counting steps doesn't need it.
    private func withoutLabelSwaps(_ span: [FootGap]) -> [FootGap] {
        guard span.count > 2 else { return span }
        let signs = [1.0, -1.0]
        func squaredLength(_ v: SIMD2<Double>) -> Double { v.x * v.x + v.y * v.y }
        // cost[a][b]: the smoothest way to get here with sign a one frame ago and sign b now.
        var cost = signs.map { first in
            signs.map { second in squaredLength(second * span[1].offset - first * span[0].offset) }
        }
        var cameFrom: [[[Int]]] = []
        for i in 2..<span.count {
            let (a, b, c) = (span[i - 2], span[i - 1], span[i])
            let stretch = (c.time - b.time) / (b.time - a.time)
            var next = [[0.0, 0.0], [0.0, 0.0]]
            var from = [[0, 0], [0, 0]]
            for one in 0..<2 {
                for now in 0..<2 {
                    let options = (0..<2).map { two -> Double in
                        let before = signs[one] * b.offset
                        let expected = before + stretch * (before - signs[two] * a.offset)
                        return cost[two][one] + squaredLength(signs[now] * c.offset - expected)
                    }
                    from[one][now] = options[0] <= options[1] ? 0 : 1
                    next[one][now] = options[from[one][now]]
                }
            }
            cost = next
            cameFrom.append(from)
        }

        var (one, now) = (0, 0)
        for a in 0..<2 { for b in 0..<2 where cost[a][b] < cost[one][now] { (one, now) = (a, b) } }
        var chosen = [now, one]
        for from in cameFrom.reversed() {
            (one, now) = (from[one][now], one)
            chosen.append(one)
        }
        return zip(span, chosen.reversed()).map { gap, sign in FootGap(time: gap.time, offset: signs[sign] * gap.offset) }
    }

    private func medianLegLength(_ poses: [PoseDetectionResult]) -> Double? {
        let sides: [(BodyJoint, BodyJoint, BodyJoint)] = [(.leftHip, .leftKnee, .leftAnkle), (.rightHip, .rightKnee, .rightAnkle)]
        return median(poses.flatMap { pose in
            sides.compactMap { side -> Double? in
                guard let hip = keypoint(side.0, in: pose), let knee = keypoint(side.1, in: pose),
                      let ankle = keypoint(side.2, in: pose) else { return nil }
                return Double(distance(hip.position, knee.position) + distance(knee.position, ankle.position))
            }
        })
    }

    private func averageTorsoLeanDegrees(_ poses: [PoseDetectionResult]) -> Double? {
        let angles = poses.compactMap { pose -> Double? in
            guard
                let leftShoulder = keypoint(.leftShoulder, in: pose),
                let rightShoulder = keypoint(.rightShoulder, in: pose),
                let leftHip = keypoint(.leftHip, in: pose),
                let rightHip = keypoint(.rightHip, in: pose)
            else { return nil }

            let shoulderMid = midpoint(leftShoulder.position, rightShoulder.position)
            let hipMid = midpoint(leftHip.position, rightHip.position)
            let dx = Double(shoulderMid.x - hipMid.x)
            let dy = Double(shoulderMid.y - hipMid.y)
            guard abs(dy) > 0.0001 else { return nil }
            return abs(atan2(dx, dy)) * 180.0 / .pi
        }

        return mean(angles)
    }

    /// How much the hips go up and down with the steps, in leg lengths.
    ///
    /// Measured one second at a time, which holds at least two steps. Over a whole clip the runner
    /// also drifts up and down in the picture and gets nearer or further away, and that isn't bounce.
    private func verticalOscillationRatio(_ poses: [PoseDetectionResult]) -> Double? {
        let window: TimeInterval = 1
        var hips: [(time: TimeInterval, y: Double)] = []
        var legs: [(time: TimeInterval, length: Double)] = []
        for pose in poses {
            let time = pose.timestamp.timeIntervalSince1970
            guard time.isFinite, let leftHip = keypoint(.leftHip, in: pose),
                  let rightHip = keypoint(.rightHip, in: pose) else { continue }
            hips.append((time, Double(leftHip.position.y + rightHip.position.y) / 2))
            if let length = medianLegLength([pose]) { legs.append((time, length)) }
        }
        guard let first = hips.map(\.time).min(), let last = hips.map(\.time).max() else { return nil }

        var ratios: [Double] = []
        for step in 0..<max(0, Int(((last - first) / (window / 2)).rounded(.up))) {
            let start = first + Double(step) * window / 2
            let seen = hips.filter { $0.time >= start && $0.time < start + window }
            // With the hips hidden for part of the second, a step or its high point may be missing.
            guard seen.count >= 10, let from = seen.first?.time, let to = seen.last?.time, to - from >= 0.8 * window,
                  zip(seen, seen.dropFirst()).allSatisfy({ $1.time - $0.time <= 0.2 }),
                  let leg = median(legs.filter { $0.time >= start && $0.time < start + window }.map(\.length)), leg > 0,
                  let spread = spreadAroundTrend(seen) else { continue }
            ratios.append(spread / leg)
        }
        // One second alone could be a stumble or a jump in the tracking.
        return ratios.count >= 2 ? median(ratios) : nil
    }

    /// The standard deviation from the straight line that fits the points best.
    private func spreadAroundTrend(_ points: [(time: TimeInterval, y: Double)]) -> Double? {
        guard let meanTime = mean(points.map(\.time)), let meanY = mean(points.map(\.y)) else { return nil }
        let timeSpread = points.reduce(0) { $0 + ($1.time - meanTime) * ($1.time - meanTime) }
        guard timeSpread > 0 else { return nil }
        let slope = points.reduce(0) { $0 + ($1.time - meanTime) * ($1.y - meanY) } / timeSpread
        return standardDeviation(points.map { $0.y - meanY - slope * ($0.time - meanTime) })
    }

    private func strideSymmetryRatio(_ poses: [PoseDetectionResult]) -> Double? {
        // Measured from the hips. When the runner crosses the picture, both feet cross it too.
        func swing(_ ankle: BodyJoint) -> [Double] {
            poses.compactMap { pose in
                guard let foot = keypoint(ankle, in: pose),
                      let leftHip = keypoint(.leftHip, in: pose),
                      let rightHip = keypoint(.rightHip, in: pose) else { return nil }
                return Double(foot.position.x - midpoint(leftHip.position, rightHip.position).x)
            }
        }
        let leftX = swing(.leftAnkle)
        let rightX = swing(.rightAnkle)
        guard leftX.count > 6, rightX.count > 6 else { return nil }

        let leftAmp = (leftX.max() ?? 0) - (leftX.min() ?? 0)
        let rightAmp = (rightX.max() ?? 0) - (rightX.min() ?? 0)
        let larger = max(leftAmp, rightAmp)
        guard larger > 0 else { return nil }
        return min(leftAmp, rightAmp) / larger
    }

    private func overstrideRatio(_ poses: [PoseDetectionResult]) -> Double? {
        let ratios = poses.compactMap { pose -> Double? in
            guard
                let leftAnkle = keypoint(.leftAnkle, in: pose),
                let rightAnkle = keypoint(.rightAnkle, in: pose),
                let leftHip = keypoint(.leftHip, in: pose),
                let rightHip = keypoint(.rightHip, in: pose),
                let leftKnee = keypoint(.leftKnee, in: pose),
                let rightKnee = keypoint(.rightKnee, in: pose)
            else { return nil }

            let strideSpan = Double(abs(leftAnkle.position.x - rightAnkle.position.x))
            let hipWidth = Double(abs(leftHip.position.x - rightHip.position.x))
            let legScale = Double(distance(leftHip.position, leftKnee.position) + distance(rightHip.position, rightKnee.position)) / 2.0
            let normalizer = max(0.0001, max(hipWidth, legScale))
            return strideSpan / normalizer
        }

        return mean(ratios)
    }

    private func keypoint(_ joint: BodyJoint, in pose: PoseDetectionResult) -> PoseKeypoint? {
        pose.keypoints.first(where: { $0.name == joint.rawValue })
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2.0, y: (a.y + b.y) / 2.0)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return sqrt(dx * dx + dy * dy)
    }

    private func median(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }

    private func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func standardDeviation(_ values: [Double]) -> Double? {
        guard values.count > 1, let avg = mean(values) else { return nil }
        let variance = values.reduce(0.0) { partial, value in
            let delta = value - avg
            return partial + (delta * delta)
        } / Double(values.count)
        return sqrt(variance)
    }

    // MARK: - Error Conversion

    private func convertSquatError(_ error: SquatAnalysisError) -> AnalysisError {
        switch error {
        case .noPoseData:
            return .noPoseData
        case .insufficientValidFrames(let count, let required):
            return .insufficientFrames(actual: count, required: required)
        case .missingRequiredKeypoints(let missing):
            return .missingKeypoints(missing: missing)
        case .lowPoseConfidence(let avg, let threshold):
            return .lowConfidence(averageConfidence: avg, threshold: threshold)
        case .noMovementPhasesDetected:
            return .noMovementDetected
        case .invalidPoseSequence(let reason):
            return .analysisFailed(reason: reason)
        }
    }
}

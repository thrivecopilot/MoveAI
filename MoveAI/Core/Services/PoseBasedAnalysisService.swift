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

    private func estimateCadenceSpm(_ poses: [PoseDetectionResult]) -> Double? {
        // Keep the existing estimator for uninterrupted footage. Steps in a long tracking gap
        // are unknown: never count a sign change across it. One leg hides the other for a
        // moment in every step, and a gap that short can't hide more than one crossing.
        let longestBridgedGap: TimeInterval = 0.15
        var spans: [[(sign: Int, time: TimeInterval)]] = []
        var span: [(sign: Int, time: TimeInterval)] = []
        var previousIndex: Int?
        for pose in poses {
            let time = pose.timestamp.timeIntervalSince1970
            guard let left = keypoint(.leftAnkle, in: pose),
                  let right = keypoint(.rightAnkle, in: pose),
                  time.isFinite, left.position.x.isFinite, right.position.x.isFinite else {
                previousIndex = nil
                continue
            }
            if let last = span.last {
                let isNextFrame = previousIndex.map { pose.frameIndex > 0 && pose.frameIndex - 1 == $0 } ?? false
                if time <= last.time || (!isNextFrame && time - last.time > longestBridgedGap) {
                    spans.append(span)
                    span = []
                }
            }
            span.append((left.position.x >= right.position.x ? 1 : -1, time))
            previousIndex = pose.frameIndex
        }
        if !span.isEmpty { spans.append(span) }

        var steps = 0
        var observedTime: TimeInterval = 0
        for samples in spans where samples.count >= 8 {
            var lastSign = samples[0].sign
            var framesSinceChange = 0
            var changes: [TimeInterval] = []
            var crossingTime: TimeInterval?
            for sample in samples.dropFirst() {
                framesSinceChange += 1
                if sample.sign == lastSign {
                    crossingTime = nil
                } else if crossingTime == nil {
                    crossingTime = sample.time
                }
                if let crossing = crossingTime, framesSinceChange >= 4 {
                    // The first crossing in a truncated span may need a few more
                    // samples for confirmation. Time the crossing, not its confirmation.
                    changes.append(crossing)
                    crossingTime = nil
                    lastSign = sample.sign
                    framesSinceChange = 0
                }
            }
            if samples.count == poses.count {
                let duration = max(0.5, samples[samples.count - 1].time - samples[0].time)
                return changes.isEmpty ? nil : Double(changes.count) * 60 / duration
            }
            // Count only complete step intervals inside each observed span. Fragment
            // edges need not coincide with a footfall; a single crossing has no period.
            if changes.count >= 2, let first = changes.first, let last = changes.last {
                steps += changes.count - 1
                observedTime += last - first
            }
        }
        return observedTime > 0 ? Double(steps) * 60 / observedTime : nil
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

    private func verticalOscillationRatio(_ poses: [PoseDetectionResult]) -> Double? {
        let hipMidY: [Double] = poses.compactMap { pose in
            guard
                let leftHip = keypoint(.leftHip, in: pose),
                let rightHip = keypoint(.rightHip, in: pose)
            else { return nil }
            return Double((leftHip.position.y + rightHip.position.y) / 2.0)
        }

        let referenceLegLengths = poses.compactMap { pose -> Double? in
            guard
                let leftHip = keypoint(.leftHip, in: pose),
                let leftKnee = keypoint(.leftKnee, in: pose),
                let leftAnkle = keypoint(.leftAnkle, in: pose),
                let rightHip = keypoint(.rightHip, in: pose),
                let rightKnee = keypoint(.rightKnee, in: pose),
                let rightAnkle = keypoint(.rightAnkle, in: pose)
            else { return nil }

            let leftLeg = distance(leftHip.position, leftKnee.position) + distance(leftKnee.position, leftAnkle.position)
            let rightLeg = distance(rightHip.position, rightKnee.position) + distance(rightKnee.position, rightAnkle.position)
            return Double((leftLeg + rightLeg) / 2.0)
        }

        guard let stdev = standardDeviation(hipMidY), let legLength = mean(referenceLegLengths), legLength > 0 else {
            return nil
        }
        return stdev / legLength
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

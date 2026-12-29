//
//  SquatRepFilter.swift
//  MoveAI
//
//  Keeps only the rep candidates that are actually squats. Port of the web
//  engine's rep-filter.js (prehab2perform: prototype/move-analyzer/rep-filter.js);
//  keep the two in step.
//

import Foundation
import CoreGraphics

/// The rep detector works from hip height alone, so walking the bar out,
/// re-racking it, or shifting about between reps can all look like a shallow
/// rep. This runs on camera-normalized poses (see `PoseNormalizer`), where
/// heights are measured from the feet in units of shin length, and applies two
/// tests a squat always passes and those movements do not:
///
/// - the hips drop by at least `minHipDrop` shin lengths, and
/// - a knee bends past `maxKneeAngle`, or a front view shows bilateral thigh shortening.
///
/// It also re-judges "came back up" against the rep's own start, which is
/// steadier than comparing with the first frames of the clip.
enum SquatRepFilter {

    /// Shin lengths.
    static let minHipDrop: Double = 0.4
    /// Degrees; 180 is a straight leg.
    static let maxKneeAngle: Double = 130
    static let minReturnFraction: Double = 0.8
    /// Seconds after a rep's end in which standing up can still finish.
    static let maxFinishTime: Double = 1.0
    /// Share of the drop the hips may dip while still standing up. More is a new descent.
    static let maxFinishDip: Double = 0.1

    static func keepSquatReps(_ reps: [SquatRep], poses: [PoseDetectionResult], smoothedHeights: [Double], cameraAngle: CameraAngle = .side) -> [SquatRep] {
        guard !smoothedHeights.isEmpty else { return [] }
        var kept: [SquatRep] = []
        for rep in reps {
            guard rep.startFrame >= 0, rep.startFrame < smoothedHeights.count,
                  rep.bottomFrame >= 0, rep.bottomFrame < smoothedHeights.count else { continue }
            let top = smoothedHeights[rep.startFrame]
            let bottom = smoothedHeights[rep.bottomFrame]
            let drop = top - bottom
            if drop / PoseNormalizer.shinRef < minHipDrop { continue }
            // An edge candidate lacks a standing peak. A large stance-width change
            // before its bottom is evidence of a walk-out, not an immediate first rep.
            if rep.startFrame == 0, let change = stanceWidthChange(in: poses, rep: rep),
               change > 0.2 * PoseNormalizer.shinRef { continue }
            if minKneeAngle(in: poses, rep: rep) > maxKneeAngle,
               !(cameraAngle == .front && hasFrontBend(in: poses, rep: rep)) { continue }
            let end = highestPoint(after: rep, drop: drop, poses: poses, smoothedHeights: smoothedHeights)
            let returnedToStart = end - bottom >= minReturnFraction * drop
            kept.append(SquatRep(
                repNumber: kept.count + 1,
                startFrame: rep.startFrame,
                endFrame: rep.endFrame,
                startTime: rep.startTime,
                endTime: rep.endTime,
                isFullRep: returnedToStart,
                bottomFrame: rep.bottomFrame,
                bottomTime: rep.bottomTime,
                reachedDepth: true,
                returnedToStart: returnedToStart
            ))
        }
        return kept
    }

    /// A small dip on the way up can end a rep just before the lifter is standing, so follow
    /// the hips a little further, until they go down again.
    private static func highestPoint(after rep: SquatRep, drop: Double, poses: [PoseDetectionResult], smoothedHeights: [Double]) -> Double {
        let last = smoothedHeights.count - 1
        var index = min(max(rep.endFrame, 0), last)
        var highest = smoothedHeights[index]
        while index < last, index + 1 < poses.count,
              poses[index + 1].timestamp.timeIntervalSince1970 - rep.endTime <= maxFinishTime {
            index += 1
            if smoothedHeights[index] < highest - maxFinishDip * drop { break }
            highest = max(highest, smoothedHeights[index])
        }
        return highest
    }

    // Flexion into the image plane can leave the projected knee almost straight.
    // Look for both thighs shortening while the feet stay level and the stance stable.
    private static func hasFrontBend(in poses: [PoseDetectionResult], rep: SquatRep) -> Bool {
        guard poses.indices.contains(rep.startFrame), poses.indices.contains(rep.bottomFrame) else { return false }
        let top = poses[rep.startFrame], bottom = poses[rep.bottomFrame]
        let shin = CGFloat(PoseNormalizer.shinRef)
        for side in ["left", "right"] {
            guard let topHip = position(top, side + "Hip"), let topKnee = position(top, side + "Knee"),
                  let lowHip = position(bottom, side + "Hip"), let lowKnee = position(bottom, side + "Knee"),
                  (topHip.y - topKnee.y) - (lowHip.y - lowKnee.y) >= 0.25 * shin else { return false }
        }
        guard let topLeft = position(top, "leftAnkle"), let topRight = position(top, "rightAnkle"),
              let lowLeft = position(bottom, "leftAnkle"), let lowRight = position(bottom, "rightAnkle") else { return false }
        let widthChange = abs(abs(topLeft.x - topRight.x) - abs(lowLeft.x - lowRight.x))
        return abs(topLeft.y - topRight.y) <= 0.15 * shin && abs(lowLeft.y - lowRight.y) <= 0.15 * shin
            && widthChange <= 0.2 * shin
    }

    private static func position(_ pose: PoseDetectionResult, _ name: String) -> CGPoint? {
        pose.keypoints.first { $0.name == name && $0.confidence >= 0.3 }?.position
    }

    private static func stanceWidthChange(in poses: [PoseDetectionResult], rep: SquatRep) -> Double? {
        guard poses.indices.contains(rep.startFrame), poses.indices.contains(rep.bottomFrame) else { return nil }
        func width(_ pose: PoseDetectionResult) -> Double? {
            guard let left = position(pose, "leftAnkle"), let right = position(pose, "rightAnkle") else { return nil }
            return Double(abs(left.x - right.x))
        }
        guard let top = width(poses[rep.startFrame]), let bottom = width(poses[rep.bottomFrame]) else { return nil }
        return abs(top - bottom)
    }

    private static func minKneeAngle(in poses: [PoseDetectionResult], rep: SquatRep) -> Double {
        var smallest = 180.0
        guard !poses.isEmpty, rep.startFrame <= rep.endFrame else { return smallest }
        let last = min(rep.endFrame, poses.count - 1)
        guard rep.startFrame <= last else { return smallest }
        for index in max(rep.startFrame, 0)...last {
            let pose = poses[index]
            func position(_ name: String) -> CGPoint? {
                guard let keypoint = pose.keypoints.first(where: { $0.name == name }), keypoint.confidence >= 0.3 else { return nil }
                return keypoint.position
            }
            for side in ["left", "right"] {
                guard let hip = position("\(side)Hip"),
                      let knee = position("\(side)Knee"),
                      let ankle = position("\(side)Ankle") else { continue }
                smallest = min(smallest, PoseAnalysisHelpers.calculateAngle(point1: hip, point2: knee, point3: ankle))
            }
        }
        return smallest
    }
}

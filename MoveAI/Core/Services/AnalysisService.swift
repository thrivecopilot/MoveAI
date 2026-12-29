//
//  AnalysisService.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation

protocol AnalysisServiceProtocol {
    func analyzeMovement(_ recording: MovementRecording) async throws -> AnalysisResult
}



// MARK: - Detailed Error Protocol

protocol DetailedError: LocalizedError {
    var primaryMessage: String { get }
    var diagnosticInfo: String? { get }
    var userTips: [String] { get }
    var recoverySuggestion: String? { get }
}

extension DetailedError {
    var errorDescription: String? {
        return primaryMessage
    }
}

// MARK: - Analysis Error

enum AnalysisError: DetailedError {
    case notImplemented
    case muayThaiAnalysisDisabled
    case muayThaiTechniqueRequired
    case muayThaiTechniqueAutoDetectionFailed(confidence: Double?)
    case noPoseData
    case insufficientFrames(actual: Int, required: Int)
    case missingKeypoints(missing: [String])
    case lowConfidence(averageConfidence: Double, threshold: Double)
    case noMovementDetected
    case cameraAngleIssue
    case analysisFailed(reason: String)
    case invalidVideo
    case videoProcessingFailed(String)
    case unsupportedVideoFormat
    case videoCorrupted
    case processingTimeout
    
    var primaryMessage: String {
        switch self {
        case .notImplemented:
            return "This movement can't be checked yet."
        case .muayThaiAnalysisDisabled:
            return "Muay Thai can't be checked in this version of the app."
        case .muayThaiTechniqueRequired:
            return "Choose the strike first."
        case .muayThaiTechniqueAutoDetectionFailed:
            return "It isn't clear which strike this is."
        case .noPoseData:
            return "There is no body to follow in this clip."
        case .insufficientFrames:
            return "Your body is in view for too short a time. Film the whole set, head to feet."
        case .missingKeypoints(let missing):
            return "\(Self.bodyParts(missing)) can't be seen. Film your whole body, head to feet."
        case .lowConfidence:
            return "Your body is hard to make out. Try more light and a plain background."
        case .noMovementDetected:
            return "No reps found. Film the whole movement, start to finish."
        case .cameraAngleIssue:
            return "This angle doesn't show enough. Film from the side."
        case .analysisFailed:
            return "Your movement couldn't be followed all the way. Film the whole set again."
        case .invalidVideo:
            return "Invalid video file for analysis"
        case .videoProcessingFailed(let reason):
            return "Video processing failed: \(reason)"
        case .unsupportedVideoFormat:
            return "Video format is not supported. Please use MP4 or MOV format."
        case .videoCorrupted:
            return "Video file appears to be corrupted or unreadable"
        case .processingTimeout:
            return "Video processing took too long. Please try a shorter video."
        }
    }
    
    /// "Your hips and knees", from joint names such as "leftHip".
    private static func bodyParts(_ joints: [String]) -> String {
        let names = ["Shoulder": "shoulders", "Elbow": "elbows", "Wrist": "hands", "Hip": "hips", "Knee": "knees", "Ankle": "feet"]
        var parts: [String] = []
        for joint in joints {
            guard let part = names.first(where: { joint.hasSuffix($0.key) })?.value, !parts.contains(part) else { continue }
            parts.append(part)
        }
        guard let last = parts.popLast() else { return "Part of your body" }
        return "Your " + (parts.isEmpty ? last : parts.joined(separator: ", ") + " and " + last)
    }

    var diagnosticInfo: String? {
        switch self {
        case .insufficientFrames(let actual, let required):
            return "Detected \(actual) valid frames, but need at least \(required) frames for analysis"
        case .missingKeypoints(let missing):
            return "Missing keypoints: \(missing.joined(separator: ", "))"
        case .lowConfidence(let avg, let threshold):
            return "Average confidence: \(String(format: "%.2f", avg)), threshold: \(String(format: "%.2f", threshold))"
        case .analysisFailed(let reason):
            return reason
        default:
            return nil
        }
    }
    
    var userTips: [String] {
        switch self {
        case .noPoseData:
            return VideoCaptureTips.tipsForNoPoseData
        case .insufficientFrames:
            return VideoCaptureTips.tipsForInsufficientFrames
        case .missingKeypoints:
            return VideoCaptureTips.tipsForMissingKeypoints
        case .lowConfidence:
            return VideoCaptureTips.tipsForLowConfidence
        case .noMovementDetected:
            return VideoCaptureTips.tipsForNoMovement
        case .cameraAngleIssue:
            return VideoCaptureTips.tipsForCameraAngle
        case .muayThaiAnalysisDisabled:
            return ["Muay Thai analysis is temporarily disabled in this build.", "Try again in a build with Muay Thai analysis enabled."]
        case .muayThaiTechniqueRequired:
            return ["Select a specific Muay Thai movement before running analysis.", "Then record or upload your set again for technique-specific feedback."]
        case .muayThaiTechniqueAutoDetectionFailed:
            return ["Auto-detection could not confidently identify the movement in this clip.", "Choose the movement manually, or upload a clip with clearer full-body visibility and a distinct strike pattern."]
        case .videoProcessingFailed, .unsupportedVideoFormat, .videoCorrupted, .processingTimeout:
            return VideoCaptureTips.tipsForVideoProcessing
        default:
            return VideoCaptureTips.generalTips
        }
    }
    
    var recoverySuggestion: String? {
        switch self {
        case .insufficientFrames:
            return "Try recording for at least 3-5 seconds with continuous movement"
        case .missingKeypoints:
            return "Reposition yourself so your full body is visible in the frame"
        case .lowConfidence:
            return "Improve lighting and ensure clear background contrast"
        case .cameraAngleIssue:
            return "Position camera at a 45-90 degree angle to your side"
        case .muayThaiAnalysisDisabled:
            return "Use a build with Muay Thai analysis enabled"
        case .muayThaiTechniqueRequired:
            return "Choose jab, cross, hook, kick, knee, elbow, or movement before analysis"
        case .muayThaiTechniqueAutoDetectionFailed:
            return "Select the movement manually or upload a clearer clip with one primary strike pattern"
        case .unsupportedVideoFormat:
            return "Convert your video to MP4 or MOV format and try again"
        case .videoCorrupted:
            return "Try selecting a different video file"
        case .processingTimeout:
            return "Try with a shorter video (under 30 seconds)"
        default:
            return "Try recording again with better positioning and lighting"
        }
    }
}

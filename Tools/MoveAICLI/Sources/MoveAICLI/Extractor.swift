//
//  Extractor.swift
//  MoveAICLI
//
//  Video -> poses JSON, read the same way as in the app.
//

import Foundation
import AVFoundation
import MoveAICore

enum Extractor {
    
    /// Extract poses from video and write to JSON file
    static func extract(videoPath: String, outputPath: String) async throws {
        let videoURL = URL(fileURLWithPath: videoPath)
        let outputURL = URL(fileURLWithPath: outputPath)
        
        print("🎬 Extracting poses from \(videoPath)...")
        print("  Output: \(outputURL.path)")
        
        try VideoProcessingHelpers.validateVideo(at: videoURL)
        guard VideoProcessingHelpers.isVideoFormatSupported(videoURL) else {
            throw VideoProcessingError.unsupportedFormat
        }
        
        let asset = AVAsset(url: videoURL)
        let duration = try await VideoProcessingHelpers.getVideoDuration(asset)
        var lastTenth = 0
        let poses = try await VideoPoseReader.poses(in: asset, duration: duration) { fraction in
            let tenth = Int(fraction * 10)
            if tenth > lastTenth {
                lastTenth = tenth
                print("  Progress: \(tenth * 10)%")
            }
        }
        guard !poses.isEmpty else {
            throw VideoProcessingError.noFramesExtracted
        }

        try savePoses(poses, to: outputURL)
        print("✅ Extracted \(poses.count) poses to \(outputPath)")
    }

    private static func savePoses(_ poses: [PoseDetectionResult], to url: URL) throws {
        let parent = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        
        let tempURL = parent.appendingPathComponent(".\(url.lastPathComponent).tmp")
        
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        
        let data = try encoder.encode(poses)
        try data.write(to: tempURL)
        
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.moveItem(at: tempURL, to: url)
        
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw VideoProcessingError.processingFailed("Cache file was not created at \(url.path)")
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let size = attrs[.size] as? Int ?? 0
        guard size > 0 else {
            throw VideoProcessingError.processingFailed("Cache file is empty after write")
        }
        print("  Wrote \(size) bytes to \(url.path)")
    }
}

//
//  CameraService.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
import AVFoundation
import UIKit
import Vision

@MainActor
class CameraService: NSObject, ObservableObject {
    @Published private var recordingState: CameraRecordingState = .idle
    var isRecording: Bool { recordingState.isRecording }
    var isFinishingRecording: Bool { recordingState.isFinishing }
    var canSwitchCamera: Bool { recordingState.canStart }
    var canStartRecording: Bool { recordingState.canStart && videoInput != nil && videoOutput != nil }
    var completedRecording: CameraRecordingState.Completion? { recordingState.completion }
    @Published var recordingDuration: TimeInterval = 0
    @Published var hasPermission = false {
        didSet {
            Log.video.debug("📷 CameraService: hasPermission changed from \(oldValue) to \(self.hasPermission)")
        }
    }
    
    // Pose analysis
    @Published var poseAnalysisService = PoseAnalysisService()
    @Published var isPoseDetectionEnabled = true
    @Published var errorMessage: String?
    
    private let captureSession = AVCaptureSession()
    @Published private var videoOutput: AVCaptureMovieFileOutput?
    private var videoDataOutput: AVCaptureVideoDataOutput?
    private var recordingTimer: Timer?
    private var recordingStartTime: Date?
    @Published var currentCameraPosition: AVCaptureDevice.Position = .back
    @Published private var videoInput: AVCaptureDeviceInput?
    
    override init() {
        super.init()
        Log.video.debug("📷 CameraService: Initializing CameraService")
        hasPermission = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    }
    
    // MARK: - Permission Management
    
    func checkPermissions() {
        Log.video.debug("📷 CameraService: Checking camera permissions...")
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            Log.video.debug("✅ CameraService: Camera permission already granted")
            hasPermission = true
            // Note: setupCaptureSession() will be called by requestPermissionAndSetup()
        case .notDetermined:
            Log.video.debug("❓ CameraService: Camera permission not determined, requesting...")
            requestPermission()
        case .denied, .restricted:
            Log.video.error("CameraService: Camera permission denied or restricted")
            hasPermission = false
            errorMessage = "Camera access is required to record movements"
        @unknown default:
            Log.video.error("CameraService: Unknown camera permission status")
            hasPermission = false
        }
    }
    
    private func requestPermission() {
        Log.video.debug("📷 CameraService: Requesting camera permission...")
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                Log.video.debug("📷 CameraService: Permission request result: \(granted)")
                self?.hasPermission = granted
                if granted {
                    Log.video.debug("✅ CameraService: Permission granted, setting up capture session...")
                    self?.setupCaptureSession()
                } else {
                    Log.video.error("CameraService: Permission denied")
                    self?.errorMessage = "Camera access denied. Please enable in Settings."
                }
            }
        }
    }
    
    // MARK: - Capture Session Setup
    
    func setupCaptureSession() {
        guard hasPermission else { 
            Log.video.error("CameraService: No permission to setup capture session")
            return 
        }
        
        Log.video.debug("📷 CameraService: Setting up capture session...")
        
        captureSession.beginConfiguration()
        
        // Configure session preset for high quality video
        if captureSession.canSetSessionPreset(.high) {
            captureSession.sessionPreset = .high
        }
        
        // Add video input
        guard let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: currentCameraPosition),
              let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
              captureSession.canAddInput(videoInput) else {
            errorMessage = "Failed to setup camera input"
            Log.video.error("CameraService: Failed to setup camera input")
            captureSession.commitConfiguration()
            return
        }
        
        self.videoInput = videoInput
        captureSession.addInput(videoInput)
        Log.video.debug("✅ CameraService: Video input added for \(self.currentCameraPosition == .back ? "back" : "front") camera")
        
        // Add video output for recording
        let movieOutput = AVCaptureMovieFileOutput()
        if captureSession.canAddOutput(movieOutput) {
            captureSession.addOutput(movieOutput)
            videoOutput = movieOutput
            Log.video.debug("✅ CameraService: Video output added")
        } else {
            Log.video.error("CameraService: Failed to add video output")
        }
        
        // Add video data output for pose detection
        let dataOutput = AVCaptureVideoDataOutput()
        dataOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "video.data.queue"))
        dataOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        
        if captureSession.canAddOutput(dataOutput) {
            captureSession.addOutput(dataOutput)
            videoDataOutput = dataOutput
            Log.video.debug("✅ CameraService: Video data output added for pose detection")
        } else {
            Log.video.error("CameraService: Failed to add video data output")
        }
        
        // Configure video output settings
        if let connection = movieOutput.connection(with: .video) {
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .auto
            }
        }
        
        captureSession.commitConfiguration()
        Log.video.debug("✅ CameraService: Capture session configured successfully")
    }
    
    // MARK: - Recording Control
    
    func startRecording(for movementType: MovementType) {
        guard canStartRecording, hasPermission, let videoOutput = videoOutput else {
            errorMessage = "Camera not ready for recording"
            return
        }

        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let fileName = "\(movementType.rawValue)_\(UUID().uuidString).mov"
        let fileURL = documentsPath.appendingPathComponent(fileName)

        guard recordingState.begin(fileURL) else { return }
        recordingStartTime = Date()
        recordingDuration = 0
        videoOutput.startRecording(to: fileURL, recordingDelegate: self)

        // A queued timer update after a finish must not advance the duration.
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording, let startTime = self.recordingStartTime else { return }
                self.recordingDuration = Date().timeIntervalSince(startTime)
            }
        }
    }

    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        recordingStartTime = nil
    }

    /// Stop and let the delegate publish the terminal result, just as it
    /// would if the camera had stopped recording without a button press.
    func finishRecording() {
        guard recordingState.requestStop() else { return }
        stopRecordingTimer()
        videoOutput?.stopRecording()
    }

    func takeCompletedRecording(_ expected: CameraRecordingState.Completion) -> CameraRecordingState.Completion? {
        recordingState.takeCompletion(expected)
    }

    /// Discard the current movie, even if Stop was already requested or
    /// its completion hasn't reached the view yet.
    func cancelRecording() {
        let action = recordingState.cancel()
        stopRecordingTimer()
        switch action {
        case .stop:
            videoOutput?.stopRecording()
        case .delete(let url):
            try? FileManager.default.removeItem(at: url)
        case .none:
            break
        }
    }

    // MARK: - Preview Layer
    
    func createPreviewLayer() -> AVCaptureVideoPreviewLayer {
        let previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.videoGravity = .resizeAspectFill
        return previewLayer
    }
    
    func getVideoDimensions() -> CGSize {
        guard let videoOutput = videoDataOutput,
              let connection = videoOutput.connection(with: .video),
              let videoDevice = videoInput?.device else {
            Log.video.error("CameraService: Cannot get video dimensions - no video output or device")
            return CGSize(width: 1920, height: 1080) // Default fallback
        }
        
        let formatDescription = videoDevice.activeFormat.formatDescription
        let dimensions = CMVideoFormatDescriptionGetDimensions(formatDescription)
        let size = CGSize(width: Int(dimensions.width), height: Int(dimensions.height))
        
        Log.video.debug("📷 CameraService: Video dimensions: \(String(describing: size))")
        return size
    }
    
    // MARK: - Permission & Setup Management
    
    func requestPermissionAndSetup(completion: (() -> Void)? = nil) {
        Log.video.debug("📷 CameraService: Requesting permission and setting up...")
        checkPermissions()
        
        // If permission is already granted, set up the capture session
        if hasPermission {
            Log.video.debug("📷 CameraService: Permission already granted, setting up capture session...")
            setupCaptureSession()
            completion?()
        }
    }
    
    // MARK: - Session Management
    
    func startSession() {
        guard !captureSession.isRunning else { 
            Log.video.debug("📷 CameraService: Session already running")
            return 
        }
        
        Log.video.debug("📷 CameraService: Starting capture session...")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.captureSession.startRunning()
            Log.video.debug("✅ CameraService: Capture session started")
        }
    }
    
    func stopSession() {
        guard captureSession.isRunning else { 
            Log.video.debug("📷 CameraService: Session already stopped")
            return 
        }
        
        Log.video.debug("📷 CameraService: Stopping capture session...")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.captureSession.stopRunning()
            Log.video.debug("✅ CameraService: Capture session stopped")
        }
    }
    
    // MARK: - Pose Detection Control
    
    func enablePoseDetection() {
        isPoseDetectionEnabled = true
        poseAnalysisService.reset()
        Log.video.debug("✅ CameraService: Pose detection enabled")
    }
    
    func disablePoseDetection() {
        isPoseDetectionEnabled = false
        poseAnalysisService.reset()
        Log.video.debug("📷 CameraService: Pose detection disabled")
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraService: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor in
            // Some errors only say why the recording ended. The video is still good.
            let isUsable = error.map {
                ($0 as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false
            } ?? true
            switch self.recordingState.didFinish(outputFileURL, isUsable: isUsable) {
            case .present:
                self.stopRecordingTimer()
                if !isUsable {
                    self.errorMessage = "Recording failed: \(error?.localizedDescription ?? "No usable video")"
                    try? FileManager.default.removeItem(at: outputFileURL)
                }
            case .delete:
                try? FileManager.default.removeItem(at: outputFileURL)
            case .ignore:
                // Delayed or duplicate callback; never change a newer movie.
                break
            }
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { 
            Log.video.error("CameraService: Failed to get pixel buffer from sample buffer")
            return 
        }
        
        Task { @MainActor in
            // Only process frames when pose detection is enabled
            guard isPoseDetectionEnabled else { 
                Log.video.warning("CameraService: Pose detection disabled, skipping frame")
                return 
            }
            Log.video.debug("📷 CameraService: Processing frame for pose detection - isPoseDetectionEnabled: \(self.isPoseDetectionEnabled)")
            await poseAnalysisService.analyzeFrame(pixelBuffer)
        }
    }
    
    // MARK: - Camera Flip
    
    /// Nil on success (or if recording); otherwise a message for the camera screen.
    func flipCamera() -> String? {
        guard hasPermission, canSwitchCamera else { return nil }
        let target: AVCaptureDevice.Position = currentCameraPosition == .back ? .front : .back
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: target)
        let candidate = device.flatMap { try? AVCaptureDeviceInput(device: $0) }
        let result = CameraInputSwitch.replace(
            previous: videoInput, candidate: candidate,
            begin: { captureSession.beginConfiguration() }, commit: { captureSession.commitConfiguration() },
            remove: { captureSession.removeInput($0) }, canAdd: { captureSession.canAddInput($0) },
            add: { captureSession.addInput($0) }
        )
        switch result {
        case .switched:
            videoInput = candidate
            currentCameraPosition = target
            return nil
        case .keptPrevious:
            return "The other camera is unavailable. You can keep filming with this camera."
        case .noInput:
            videoInput = nil
            return "No camera is connected. Try switching again or reopen the camera."
        }
    }
}

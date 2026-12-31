//
//  CameraService.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//

import Foundation
@preconcurrency import AVFoundation
import UIKit
import Vision

@MainActor
class CameraService: NSObject, ObservableObject {
    @Published private var recordingState: CameraRecordingState = .idle
    var isRecording: Bool { recordingState.isRecording }
    var isFinishingRecording: Bool { recordingState.isFinishing }
    var canSwitchCamera: Bool { recordingState.canStart }
    var isCaptureConfigured: Bool { hasPermission && videoInput != nil && outputs.isReady }
    var canStartRecording: Bool { recordingState.canStart && isCaptureConfigured && sessionIsRunning && pendingSessionChanges == 0 }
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
    @Published private(set) var setupError: String?
    
    private let sessionCommands = CameraSessionCommands()
    private var wantsCamera = false
    @Published private var pendingSessionChanges = 0
    @Published private var sessionIsRunning = false
    @Published private(set) var previewLayer: AVCaptureVideoPreviewLayer?
    private let captureSession = AVCaptureSession()
    @Published private var outputs = CameraCaptureOutputs<AVCaptureMovieFileOutput, AVCaptureVideoDataOutput>()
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
    
    private func checkPermissions() {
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
                    if self?.wantsCamera == true { self?.queueSetup() }
                } else {
                    Log.video.error("CameraService: Permission denied")
                    self?.errorMessage = "Camera access denied. Please enable in Settings."
                }
            }
        }
    }
    
    // MARK: - Capture Session Setup
    
    private func queueSetup() {
        enqueueSessionChange {
            guard self.wantsCamera else { return }
            self.setupCaptureSession()
            await self.startConfiguredSession()
        }
    }

    private func setupCaptureSession() {
        guard hasPermission, canSwitchCamera else { return }
        if isCaptureConfigured { return }

        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }
        if captureSession.canSetSessionPreset(.high) {
            captureSession.sessionPreset = .high
        }
        if videoInput == nil {
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: currentCameraPosition),
                  let input = try? AVCaptureDeviceInput(device: device),
                  captureSession.canAddInput(input) else {
                setupError = "No camera is connected. Retry or switch cameras."
                return
            }
            captureSession.addInput(input)
            videoInput = input
        }
        attachMissingOutputs()
    }

    /// Called inside a configuration with an attached input. Keep anything that already worked.
    private func attachMissingOutputs() {
        let failure = outputs.attachMissing(movie: {
            let movie = AVCaptureMovieFileOutput()
            guard captureSession.canAddOutput(movie) else { return nil }
            captureSession.addOutput(movie)
            if let connection = movie.connection(with: .video), connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .auto
            }
            return movie
        }, frames: {
            let frames = AVCaptureVideoDataOutput()
            frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            frames.setSampleBufferDelegate(self, queue: DispatchQueue(label: "video.data.queue"))
            guard captureSession.canAddOutput(frames) else { return nil }
            captureSession.addOutput(frames)
            return frames
        })
        switch failure {
        case .movie: setupError = "The camera cannot record video yet."
        case .frames: setupError = "The camera cannot deliver video frames yet."
        case nil: setupError = nil
        }
    }

    // MARK: - Recording Control
    
    func startRecording(for movementType: MovementType) {
        guard canStartRecording, let videoOutput = outputs.movie else {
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
        outputs.movie?.stopRecording()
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
            outputs.movie?.stopRecording()
        case .delete(let url):
            try? FileManager.default.removeItem(at: url)
        case .none:
            break
        }
    }

    // MARK: - Preview Layer
    
    private func createPreviewLayer() -> AVCaptureVideoPreviewLayer {
        let previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.videoGravity = .resizeAspectFill
        return previewLayer
    }
    
    func getVideoDimensions() -> CGSize {
        guard let videoOutput = outputs.frames,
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
    
    func requestPermissionAndSetup() {
        Log.video.debug("📷 CameraService: Requesting permission and setting up...")
        wantsCamera = true
        checkPermissions()
        
        // If permission is already granted, set up the capture session
        if hasPermission {
            Log.video.debug("📷 CameraService: Permission already granted, setting up capture session...")
            queueSetup()
        }
    }
    
    // MARK: - Session Management
    
    private func enqueueSessionChange(_ action: @escaping @MainActor () async -> Void) {
        pendingSessionChanges += 1
        sessionCommands.enqueue {
            await action()
            self.pendingSessionChanges -= 1
        }
    }

    /// Called only within a queued command, after its configuration transaction has committed.
    private func startConfiguredSession() async {
        guard wantsCamera, isCaptureConfigured else { return }
        if previewLayer == nil { previewLayer = createPreviewLayer() }
        sessionIsRunning = await changeRunning(to: true)
        if !sessionIsRunning { setupError = "The camera did not start. Retry or switch cameras." }
        else { setupError = nil }
    }

    private func changeRunning(to wanted: Bool) async -> Bool {
        let session = captureSession
        return await sessionCommands.setRunning(wanted, isRunning: { session.isRunning },
                                               start: { session.startRunning() },
                                               stop: { session.stopRunning() })
    }

    func stopSession() {
        wantsCamera = false
        enqueueSessionChange {
            self.sessionIsRunning = await self.changeRunning(to: false)
            self.previewLayer = nil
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
    
    /// Returns a switch alert only when the previous camera is still usable. Setup failures stay inline.
    func flipCamera(report: @escaping @MainActor (String?) -> Void) {
        guard wantsCamera, hasPermission, canSwitchCamera else { return }
        enqueueSessionChange {
            guard self.wantsCamera else { return }
            let message = self.replaceCameraInput()
            await self.startConfiguredSession()
            if self.wantsCamera { report(message) }
        }
    }

    private func replaceCameraInput() -> String? {
        guard hasPermission, canSwitchCamera else { return nil }
        let target: AVCaptureDevice.Position = currentCameraPosition == .back ? .front : .back
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: target)
        let candidate = device.flatMap { try? AVCaptureDeviceInput(device: $0) }
        let result = CameraInputSwitch.replace(
            previous: videoInput, candidate: candidate,
            begin: { captureSession.beginConfiguration() }, commit: { captureSession.commitConfiguration() },
            remove: { captureSession.removeInput($0) }, canAdd: { captureSession.canAddInput($0) },
            add: {
                captureSession.addInput($0)
                if !outputs.isReady { attachMissingOutputs() }
            }
        )
        switch result {
        case .switched:
            videoInput = candidate
            currentCameraPosition = target
            if outputs.isReady { setupError = nil }
            return nil // A setup error, if any, is shown inline with Retry.
        case .keptPrevious:
            if setupError != nil { return nil }
            return "The other camera is unavailable. You can keep filming with this camera."
        case .noInput:
            videoInput = nil
            setupError = "No camera is connected. Retry or switch cameras."
            return nil // The inline recovery controls are actionable; do not cover them with an alert.
        }
    }
}

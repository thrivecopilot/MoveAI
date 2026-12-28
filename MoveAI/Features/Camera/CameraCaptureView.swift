//
//  CameraCaptureView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI
import AVFoundation

struct CameraCaptureView: View {
    let movementType: MovementType
    let technique: MuayThaiTechnique?
    let fightStance: FightStance?
    @ObservedObject var cameraService: CameraService
    let sessionManager: SessionManager
    let onRecordingComplete: (MovementRecording) -> Void
    let onSessionCreated: (Session) -> Void

    @State private var previewLayer: AVCaptureVideoPreviewLayer?
    @Environment(\.dismiss) private var dismiss

    init(
        movementType: MovementType,
        technique: MuayThaiTechnique? = nil,
        fightStance: FightStance? = nil,
        cameraService: CameraService,
        sessionManager: SessionManager,
        onRecordingComplete: @escaping (MovementRecording) -> Void,
        onSessionCreated: @escaping (Session) -> Void
    ) {
        self.movementType = movementType
        self.technique = technique
        self.fightStance = fightStance
        self.cameraService = cameraService
        self.sessionManager = sessionManager
        self.onRecordingComplete = onRecordingComplete
        self.onSessionCreated = onSessionCreated
        Log.video.debug("CameraCaptureView initialized for \(movementType.displayName, privacy: .public), hasPermission=\(cameraService.hasPermission)")
    }

    private var headerSubtitle: String? {
        guard movementType == .muayThai else { return nil }
        let techName = technique?.displayName ?? "Auto Detect"
        if let stance = fightStance, stance != .unknown {
            return "\(techName) · \(stance.displayName)"
        }
        return techName
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Camera Preview
            if cameraService.hasPermission {
                ZStack {
                    CameraPreviewView(previewLayer: previewLayer)
                        .ignoresSafeArea()

                    if cameraService.isPoseDetectionEnabled {
                        PoseOverlayView(
                            pose: cameraService.poseAnalysisService.currentPose,
                            previewSize: .zero,
                            flipXAxis: false
                        )
                        .ignoresSafeArea()
                    }
                }
            } else {
                permissionPrompt
            }

            // Athletic Pro HUD Overlay
            VStack(spacing: 0) {
                topHUD

                if movementType == .muayThai, !cameraService.isRecording {
                    captureTipBanner
                        .padding(.top, 10)
                }

                Spacer()

                bottomHUD
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            Log.video.debug("CameraCaptureView appeared; poseEnabled=\(cameraService.isPoseDetectionEnabled), hasPose=\(cameraService.poseAnalysisService.currentPose != nil)")
            cameraService.requestPermissionAndSetup()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if cameraService.hasPermission {
                    setupPreviewLayer()
                }
            }
        }
        .onDisappear {
            cameraService.cancelRecording()
            cameraService.stopSession()
        }
        .onChange(of: cameraService.hasPermission) { hasPermission in
            Log.video.debug("CameraCaptureView permission changed: \(hasPermission)")
            if hasPermission {
                setupPreviewLayer()
            }
        }
    }

    private var permissionPrompt: some View {
        VStack(spacing: 20) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 54, weight: .semibold))
                .foregroundColor(CoachTheme.Palette.accent)

            VStack(spacing: 8) {
                Text("Camera Access Required")
                    .font(CoachTheme.Typography.cardTitle)
                    .foregroundColor(.white)

                Text("Enable camera access to film your movements and track live pose telemetry.")
                    .font(CoachTheme.Typography.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 10) {
                Button("Request Camera Access") {
                    cameraService.requestPermissionAndSetup()
                }
                .buttonStyle(CoachPrimaryButtonStyle())

                Button("Open Settings") {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(settingsURL)
                    }
                }
                .buttonStyle(CoachSecondaryButtonStyle())
            }
            .padding(.top, 4)
        }
        .padding(24)
    }

    private var topHUD: some View {
        HStack(spacing: 12) {
            Button(action: { dismiss() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.black.opacity(0.55))
                    .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Cancel")

            Spacer()

            VStack(spacing: 2) {
                Text(movementType.displayName.uppercased())
                    .font(.system(size: 13, weight: .bold))
                    .tracking(1.0)
                    .foregroundColor(.white)

                if let subtitle = headerSubtitle {
                    Text(subtitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(CoachTheme.Palette.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.55))
            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
            .clipShape(Capsule())

            Spacer()

            Button(action: flipCamera) {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(Color.black.opacity(0.55))
                    .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .clipShape(Circle())
            }
            .accessibilityLabel("Flip Camera")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var bottomHUD: some View {
        VStack(spacing: 16) {
            if cameraService.isRecording {
                HStack(spacing: 8) {
                    Circle()
                        .fill(CoachTheme.Palette.danger)
                        .frame(width: 9, height: 9)

                    Text("REC")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.0)
                        .foregroundColor(CoachTheme.Palette.danger)

                    Text(formatDuration(cameraService.recordingDuration))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.72))
                .overlay(Capsule().stroke(CoachTheme.Palette.danger.opacity(0.45), lineWidth: 1))
                .clipShape(Capsule())
            }

            HStack(spacing: 10) {
                Button(action: {
                    CoachHaptics.selection()
                    togglePoseDetection()
                }) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(cameraService.isPoseDetectionEnabled ? CoachTheme.Palette.success : Color.gray)
                            .frame(width: 7, height: 7)
                        Text(cameraService.isPoseDetectionEnabled ? "SKELETON ON" : "SKELETON OFF")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.62))
                    .overlay(
                        Capsule().stroke(
                            cameraService.isPoseDetectionEnabled
                                ? CoachTheme.Palette.success.opacity(0.45)
                                : Color.white.opacity(0.14),
                            lineWidth: 1
                        )
                    )
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                }

                if let pose = cameraService.poseAnalysisService.currentPose, cameraService.isPoseDetectionEnabled {
                    Text("\(pose.keypoints.count) JOINTS")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(CoachTheme.Palette.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.62))
                        .overlay(Capsule().stroke(CoachTheme.Palette.accent.opacity(0.35), lineWidth: 1))
                        .clipShape(Capsule())
                }
            }

            Button(action: {
                CoachHaptics.impact(.medium)
                toggleRecording()
            }) {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 78, height: 78)

                    if cameraService.isRecording {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(CoachTheme.Palette.danger)
                            .frame(width: 32, height: 32)
                    } else {
                        Circle()
                            .fill(CoachTheme.Palette.danger)
                            .frame(width: 64, height: 64)
                    }
                }
            }
            .disabled(!cameraService.hasPermission)
            .accessibilityLabel(cameraService.isRecording ? "Stop Recording" : "Start Recording")

            Text(cameraService.isRecording ? "TAP TO STOP" : "TAP TO RECORD")
                .font(.system(size: 10.5, weight: .bold))
                .tracking(1.1)
                .foregroundColor(.white.opacity(0.75))
        }
        .padding(.bottom, 34)
        .padding(.top, 18)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.78)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func setupPreviewLayer() {
        guard cameraService.hasPermission else {
            Log.video.debug("CameraCaptureView waiting for camera permission")
            return
        }

        if previewLayer == nil {
            previewLayer = cameraService.createPreviewLayer()
            if let previewLayer = previewLayer {
                Log.video.debug("Camera preview layer created; gravity=\(previewLayer.videoGravity.rawValue, privacy: .public), bounds=\(previewLayer.bounds.debugDescription, privacy: .public)")
            }
            cameraService.startSession()
        }
    }

    private var captureTipBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "viewfinder")
                .font(.caption.weight(.semibold))
                .foregroundColor(CoachTheme.Palette.accent)
            Text(technique?.captureTip ?? MuayThaiTechnique.autoDetectCaptureTip)
                .font(.caption.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.65))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .accessibilityIdentifier("Camera.CaptureTip")
    }

    private func toggleRecording() {
        if cameraService.isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func togglePoseDetection() {
        if cameraService.isPoseDetectionEnabled {
            cameraService.disablePoseDetection()
        } else {
            cameraService.enablePoseDetection()
        }
    }

    private func startRecording() {
        cameraService.poseAnalysisService.reset()
        cameraService.startRecording(for: movementType)
    }

    private func stopRecording() {
        guard let videoURL = cameraService.stopRecording() else { return }

        let recording = MovementRecording(
            movementType: movementType,
            technique: technique,
            fightStance: fightStance,
            videoURL: videoURL,
            duration: cameraService.recordingDuration,
            poseData: cameraService.poseAnalysisService.poseHistory
        )

        let session = Session(
            movementType: recording.movementType,
            technique: recording.technique,
            fightStance: recording.fightStance,
            videoURL: recording.videoURL,
            timestamp: recording.timestamp,
            poseData: recording.poseData,
            isRecordedLive: true
        )

        sessionManager.addSession(session)
        CoachHaptics.success()

        onSessionCreated(session)
        onRecordingComplete(recording)
    }

    private func flipCamera() {
        CoachHaptics.selection()
        cameraService.flipCamera()
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

struct CameraPreviewView: UIViewRepresentable {
    let previewLayer: AVCaptureVideoPreviewLayer?

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black

        if let previewLayer = previewLayer {
            previewLayer.frame = view.bounds
            view.layer.addSublayer(previewLayer)
        }

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        uiView.layer.sublayers?.removeAll { $0 is AVCaptureVideoPreviewLayer }

        if let previewLayer = previewLayer {
            previewLayer.frame = uiView.bounds
            uiView.layer.addSublayer(previewLayer)
        }
    }
}

#Preview {
    CameraCaptureView(
        movementType: .squat,
        cameraService: CameraService(),
        sessionManager: SessionManager(),
        onRecordingComplete: { _ in },
        onSessionCreated: { _ in }
    )
}

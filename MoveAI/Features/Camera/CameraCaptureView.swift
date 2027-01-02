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

    @State private var showingRecordingError = false
    @State private var switchError: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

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
        let techName = technique?.displayName ?? "Any strike"
        if let stance = fightStance, stance != .unknown {
            return "\(techName), \(stance.displayName)"
        }
        return techName
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if cameraService.hasPermission {
                CameraPreviewView(previewLayer: cameraService.previewLayer)
                    .ignoresSafeArea()
                if cameraService.isPoseDetectionEnabled {
                    LiveFigure(
                        poses: cameraService.poseAnalysisService,
                        isMirrored: cameraService.currentCameraPosition == .front
                    )
                        .ignoresSafeArea()
                }
            }

            shade

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                if cameraService.hasPermission {
                    bottomBar
                } else {
                    permissionPrompt
                }
            }
        }
        // The camera is dark in both modes, like the video it makes.
        .environment(\.colorScheme, .dark)
        .onAppear {
            Log.video.debug("CameraCaptureView appeared; poseEnabled=\(cameraService.isPoseDetectionEnabled), hasPose=\(cameraService.poseAnalysisService.currentPose != nil)")
            cameraService.requestPermissionAndSetup()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { cameraService.refreshPermissionAfterForeground() }
        }
        .disabled(cameraService.isFinishingRecording)
        // Closing the screen discards the movie, so it can't be swiped away after Stop.
        .interactiveDismissDisabled(cameraService.isFinishingRecording)
        .onChange(of: cameraService.completedRecording) { _, result in
            if let result { completeRecording(result) }
        }
        .alert("Couldn't save that recording", isPresented: $showingRecordingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The video could not be saved. Check that your phone has free space, then film it again.")
        }
        .alert("Couldn't switch cameras", isPresented: Binding(
            get: { switchError != nil }, set: { if !$0 { switchError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(switchError ?? "")
        }
        .onDisappear {
            cameraService.cancelRecording()
            cameraService.stopSession()
        }
    }

    // MARK: - Controls

    private var shade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 150)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                .frame(height: 300)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var permissionPrompt: some View {
        VStack(alignment: .leading, spacing: 24) {
            switch cameraService.cameraAccess.prompt {
            case .allow:
                CoachHeadline(
                    text: "Let the app see you train",
                    detail: "It needs the camera to film your movement. The video stays on this phone.",
                    size: 48
                )
                Button("Allow camera") {
                    cameraService.requestPermissionAndSetup()
                }
                .buttonStyle(CoachPrimaryButtonStyle())
                .disabled(cameraService.isRequestingPermission)
            case .settings:
                CoachHeadline(
                    text: "Camera access is off",
                    detail: "Allow camera access in Settings, then return here to record.",
                    size: 48
                )
                Button("Open Settings") {
                    if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(settingsURL)
                    }
                }
                .buttonStyle(CoachPrimaryButtonStyle())
            case .unavailable:
                CoachHeadline(
                    text: "Camera access is restricted",
                    detail: "This device’s restrictions prevent recording. You can close this screen and choose an existing video instead.",
                    size: 48
                )
            case nil:
                EmptyView()
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: {
                cameraService.cancelRecording()
                dismiss()
            }) { roundIcon("xmark") }
                .accessibilityLabel("Close")

            VStack(spacing: 2) {
                if cameraService.isRecording {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(CoachTheme.Palette.danger)
                            .frame(width: 10, height: 10)
                        Text(formatDuration(cameraService.recordingDuration))
                            .coachDisplay(28)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Recording, \(Int(cameraService.recordingDuration)) seconds")
                } else {
                    Text(movementType.displayName)
                        .font(.headline)
                    if let subtitle = headerSubtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundColor(.white.opacity(0.8))
                    }
                }
            }
            .foregroundColor(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)

            Button(action: flipCamera) { roundIcon("arrow.triangle.2.circlepath.camera") }
                .accessibilityLabel("Switch camera")
                .opacity(cameraService.hasPermission && cameraService.canSwitchCamera ? 1 : 0)
                .disabled(!cameraService.hasPermission || !cameraService.canSwitchCamera)
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 14)
        .padding(.top, 12)
    }

    private var bottomBar: some View {
        VStack(spacing: 20) {
            if let message = cameraService.setupError {
                VStack(spacing: 8) {
                    Text(message)
                        .multilineTextAlignment(.center)
                    Button("Retry camera") { cameraService.requestPermissionAndSetup() }
                        .buttonStyle(CoachSecondaryButtonStyle())
                        .accessibilityIdentifier("Camera.Retry")
                }
                .padding(.horizontal, 24)
            } else if !cameraService.isRecording {
                Text(captureTip)
                    .font(.body)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.4), radius: 6)
                    .padding(.horizontal, 32)
                    .accessibilityIdentifier("Camera.CaptureTip")
            }

            HStack {
                Button {
                    CoachHaptics.selection()
                    togglePoseDetection()
                } label: {
                    roundIcon("figure.arms.open", isDimmed: !cameraService.isPoseDetectionEnabled)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Body lines")
                .accessibilityValue(cameraService.isPoseDetectionEnabled ? "On" : "Off")
                .frame(maxWidth: .infinity, alignment: .leading)

                recordButton

                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
            }
            .padding(.horizontal, 28)
        }
        .padding(.bottom, 24)
    }

    private var captureTip: String {
        if movementType == .muayThai {
            return technique?.captureTip ?? "From the side or a slight angle, head to feet in frame."
        }
        return "From the side, head to feet in frame."
    }

    private var recordButton: some View {
        Button {
            CoachHaptics.impact(.medium)
            toggleRecording()
        } label: {
            ZStack {
                Circle()
                    .stroke(Color.white, lineWidth: 4)
                    .frame(width: 80, height: 80)
                RoundedRectangle(cornerRadius: cameraService.isRecording ? 8 : 33, style: .continuous)
                    .fill(CoachTheme.Palette.danger)
                    .frame(
                        width: cameraService.isRecording ? 34 : 66,
                        height: cameraService.isRecording ? 34 : 66
                    )
                    .animation(CoachTheme.Motion.standard, value: cameraService.isRecording)
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cameraService.isRecording ? "Stop Recording" : "Start Recording")
        .disabled(!cameraService.isRecording && !cameraService.canStartRecording)
    }

    private func roundIcon(_ name: String, isDimmed: Bool = false) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .bold))
            .foregroundColor(.white.opacity(isDimmed ? 0.45 : 1))
            .frame(width: 44, height: 44)
            .background(Circle().fill(.black.opacity(0.4)))
            .contentShape(Circle())
    }

    // MARK: - Camera

    private func toggleRecording() {
        if cameraService.isRecording {
            cameraService.finishRecording()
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

    private func completeRecording(_ expected: CameraRecordingState.Completion) {
        // Cancellation or another consumer may already have taken this result.
        guard let result = cameraService.takeCompletedRecording(expected) else { return }
        guard result.isUsable else {
            showingRecordingError = true
            return
        }
        let videoURL = result.url
        let duration = cameraService.recordingDuration

        let recording = MovementRecording(
            movementType: movementType,
            technique: technique,
            fightStance: fightStance,
            videoURL: videoURL,
            duration: duration
        )

        // No poses yet: `ClipReader` reads them from the video when the clip opens.
        let session = Session(
            movementType: recording.movementType,
            technique: recording.technique,
            fightStance: recording.fightStance,
            videoURL: recording.videoURL,
            timestamp: recording.timestamp,
            isRecordedLive: true
        )

        sessionManager.addSession(session)
        CoachHaptics.success()

        onSessionCreated(session)
        onRecordingComplete(recording)
    }

    private func flipCamera() {
        CoachHaptics.selection()
        cameraService.flipCamera { switchError = $0 }
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let minutes = Int(duration) / 60
        let seconds = Int(duration) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

/// The body lines while filming. Its own view, so that a new pose redraws only this.
private struct LiveFigure: View {
    @ObservedObject var poses: PoseAnalysisService
    let isMirrored: Bool

    var body: some View {
        GeometryReader { geometry in
            // The preview fills the screen with a 9:16 picture, so part of it is cut off.
            let scale = max(geometry.size.width / 9, geometry.size.height / 16)
            let picture = CGSize(width: 9 * scale, height: 16 * scale)
            PoseFigure(
                pose: poses.currentPose,
                projection: PoseProjection(size: picture, isRecordedLive: false, isMirrored: isMirrored),
                nearSide: nil
            )
            .frame(width: picture.width, height: picture.height)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
    }
}

struct CameraPreviewView: UIViewRepresentable {
    let previewLayer: AVCaptureVideoPreviewLayer?

    func makeUIView(context: Context) -> CameraPreviewContainer {
        let view = CameraPreviewContainer()
        view.backgroundColor = .black
        view.previewLayer = previewLayer
        return view
    }

    func updateUIView(_ uiView: CameraPreviewContainer, context: Context) {
        uiView.previewLayer = previewLayer
    }
}

/// Sizes the camera picture on every layout. It can be added before the view has a size.
final class CameraPreviewContainer: UIView {
    var previewLayer: AVCaptureVideoPreviewLayer? {
        didSet {
            guard previewLayer !== oldValue else { return }
            oldValue?.removeFromSuperlayer()
            if let previewLayer { layer.addSublayer(previewLayer) }
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer?.frame = bounds
        CATransaction.commit()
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

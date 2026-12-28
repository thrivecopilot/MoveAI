//
//  VideoImportView.swift
//  MoveAI
//
//  Created by Dave Mathew on 10/11/25.
//  Requirements: docs/screens/video-review.md
//

import SwiftUI
import PhotosUI
import AVFoundation
import CoreTransferable
import UniformTypeIdentifiers

struct VideoImportView: View {
    let movementType: MovementType
    let technique: MuayThaiTechnique?
    let fightStance: FightStance?
    let sessionManager: SessionManager
    let onVideoProcessed: (MovementRecording) -> Void
    let onSessionCreated: (Session) -> Void

    @StateObject private var videoProcessor = VideoProcessor()
    @State private var selectedItem: PhotosPickerItem?
    @State private var errorMessage: String?
    @State private var showingError = false
    private let previewProcessingProgress: Double?
    private let previewProcessingStep: VideoProcessor.ProcessingStep?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    init(
        movementType: MovementType,
        technique: MuayThaiTechnique? = nil,
        fightStance: FightStance? = nil,
        sessionManager: SessionManager,
        previewProcessingProgress: Double? = nil,
        previewProcessingStep: VideoProcessor.ProcessingStep? = nil,
        onVideoProcessed: @escaping (MovementRecording) -> Void,
        onSessionCreated: @escaping (Session) -> Void
    ) {
        self.movementType = movementType
        self.technique = technique
        self.fightStance = fightStance
        self.sessionManager = sessionManager
        self.previewProcessingProgress = previewProcessingProgress
        self.previewProcessingStep = previewProcessingStep
        self.onVideoProcessed = onVideoProcessed
        self.onSessionCreated = onSessionCreated
    }

    private var isShowingProcessing: Bool {
        videoProcessor.isProcessing || previewProcessingProgress != nil
    }

    private var displayedProgress: Double {
        previewProcessingProgress ?? videoProcessor.progress
    }

    private var displayedStep: VideoProcessor.ProcessingStep {
        previewProcessingStep ?? videoProcessor.currentStep
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CoachScreenBackground()
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("VideoImport.BackgroundCanvas")

                if isShowingProcessing {
                    processingView
                } else {
                    selectionView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Upload Clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        if videoProcessor.isProcessing {
                            videoProcessor.cancel()
                        }
                        dismiss()
                    }
                }
            }
            .coachNavigationChrome()
            .coachScreenContainer()
            .onChange(of: selectedItem) { newItem in
                Task {
                    await processSelectedVideo(newItem)
                }
            }
            .alert("Error", isPresented: $showingError) {
                Button("OK") { }
            } message: {
                if let errorMessage = errorMessage {
                    Text(errorMessage)
                }
            }
        }
    }

    private var captureTips: [String] {
        var tips = VideoCaptureTips.tipsForMovement(movementType)
        if movementType == .muayThai {
            tips.insert(technique?.captureTip ?? MuayThaiTechnique.autoDetectCaptureTip, at: 0)
        }
        return tips
    }

    private var subtitleContext: String {
        if movementType == .muayThai {
            let techLabel = technique?.displayName ?? "Auto Detect"
            if let stance = fightStance, stance != .unknown {
                return "\(movementType.displayName) · \(techLabel) · \(stance.displayName)"
            }
            return "\(movementType.displayName) · \(techLabel)"
        }
        return movementType.displayName
    }

    // MARK: - Selection View

    private var selectionView: some View {
        ScrollView {
            VStack(spacing: 18) {
                CoachCard(elevated: true) {
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(CoachTheme.Palette.accent.opacity(0.14))
                                .frame(width: 64, height: 64)
                            Image(systemName: movementType.icon)
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundColor(CoachTheme.Palette.accentForeground(for: colorScheme))
                        }

                        CoachEyebrow(text: subtitleContext, color: CoachTheme.Palette.accentForeground(for: colorScheme))

                        Text("Import Training Video")
                            .font(CoachTheme.Typography.cardTitle)

                        Text("Pick a clip from your Photos library for frame-by-frame biomechanical analysis.")
                            .font(CoachTheme.Typography.body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }

                CoachCard {
                    VStack(alignment: .leading, spacing: 12) {
                        CoachEyebrow(text: "Filming Checklist")

                        ForEach(captureTips, id: \.self) { tip in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(CoachTheme.Palette.success)
                                    .font(.subheadline)
                                    .padding(.top, 1)
                                Text(tip)
                                    .font(CoachTheme.Typography.body)
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                PhotosPicker(
                    selection: $selectedItem,
                    matching: .videos,
                    photoLibrary: .shared()
                ) {
                    Label("Choose Video from Library", systemImage: "photo.on.rectangle.angled")
                        .font(CoachTheme.Typography.subtitle)
                        .foregroundColor(Color(red: 0.04, green: 0.05, blue: 0.07))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(CoachTheme.Palette.accent)
                        .clipShape(RoundedRectangle(cornerRadius: CoachTheme.Corners.control, style: .continuous))
                }
            }
            .padding(.horizontal, CoachTheme.Surfaces.screenHorizontalPadding)
            .padding(.vertical, 16)
        }
    }

    // MARK: - Processing View

    private var processingView: some View {
        VStack(spacing: 24) {
            Spacer()

            CoachScoreRing(score: displayedProgress * 100.0, size: 120, lineWidth: 8, showPercent: true)

            VStack(spacing: 8) {
                CoachEyebrow(text: subtitleContext, color: CoachTheme.Palette.accentForeground(for: colorScheme))

                Text(processingStepText)
                    .font(CoachTheme.Typography.cardTitle)

                Text("Extracting pose telemetry on-device…")
                    .font(CoachTheme.Typography.meta)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            if displayedProgress > 0.1 {
                Button("Cancel Processing") {
                    videoProcessor.cancel()
                    dismiss()
                }
                .buttonStyle(CoachSecondaryButtonStyle())
                .frame(maxWidth: 220)
                .padding(.top, 8)
            }

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("VideoImport.ProcessingView")
    }

    private var processingStepText: String {
        switch displayedStep {
        case .idle:
            return "Preparing Clip"
        case .validating:
            return "Validating Video"
        case .extractingFrames:
            return "Extracting Frames"
        case .analyzingPoses:
            return "Tracking Pose"
        case .complete:
            return "Analysis Ready"
        }
    }

    // MARK: - Video Processing

    private func processSelectedVideo(_ item: PhotosPickerItem?) async {
        guard let item = item else { return }

        do {
            let tempURL = try await importedVideoURL(from: item)
            let videoURL = try VideoStorage.importToPermanentStorage(tempURL)

            let recording = try await videoProcessor.processVideo(
                videoURL,
                movementType: movementType,
                technique: technique,
                fightStance: fightStance
            ) { _ in }

            await MainActor.run {
                let session = Session(
                    movementType: recording.movementType,
                    technique: recording.technique,
                    fightStance: recording.fightStance,
                    videoURL: recording.videoURL,
                    timestamp: recording.timestamp,
                    poseData: recording.poseData,
                    isRecordedLive: false
                )

                sessionManager.addSession(session)
                CoachHaptics.success()

                onVideoProcessed(recording)
                onSessionCreated(session)
            }

        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                showingError = true
            }
        }
    }

    private func importedVideoURL(from item: PhotosPickerItem) async throws -> URL {
        if let movie = try? await item.loadTransferable(type: ImportedVideoFile.self) {
            return movie.url
        }

        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw VideoImportError.failedToLoadVideo
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        try data.write(to: tempURL)
        return tempURL
    }
}

private struct ImportedVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let destURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: destURL)
            return Self(url: destURL)
        }
    }
}

enum VideoImportError: LocalizedError {
    case failedToLoadVideo

    var errorDescription: String? {
        switch self {
        case .failedToLoadVideo:
            return "Failed to load the selected video"
        }
    }
}

#Preview {
    VideoImportView(
        movementType: .squat,
        sessionManager: SessionManager(),
        onVideoProcessed: { _ in },
        onSessionCreated: { _ in }
    )
    .preferredColorScheme(.dark)
}

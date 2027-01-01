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

    @State private var flow = VideoImportFlow<VideoProcessor.ProcessingStep>()
    @State private var selectedItem: PhotosPickerItem?
    @State private var errorMessage: String?
    @State private var showingError = false
    /// A frame of the chosen video, shown while it is being read.
    @State private var firstFrame: UIImage?
    @State private var importTask: Task<Void, Never>?
    private let previewProcessingProgress: Double?
    private let previewTransfer: (@MainActor () async throws -> URL)?
    private let previewProcessingStep: VideoProcessor.ProcessingStep?

    @Environment(\.dismiss) private var dismiss

    init(
        movementType: MovementType,
        technique: MuayThaiTechnique? = nil,
        fightStance: FightStance? = nil,
        sessionManager: SessionManager,
        previewProcessingProgress: Double? = nil,
        previewTransfer: (@MainActor () async throws -> URL)? = nil,
        previewProcessingStep: VideoProcessor.ProcessingStep? = nil,
        onVideoProcessed: @escaping (MovementRecording) -> Void,
        onSessionCreated: @escaping (Session) -> Void
    ) {
        self.movementType = movementType
        self.technique = technique
        self.fightStance = fightStance
        self.sessionManager = sessionManager
        self.previewProcessingProgress = previewProcessingProgress
        self.previewTransfer = previewTransfer
        self.previewProcessingStep = previewProcessingStep
        self.onVideoProcessed = onVideoProcessed
        self.onSessionCreated = onSessionCreated
    }

    private var isShowingProcessing: Bool {
        flow.attempt != nil || previewProcessingProgress != nil
    }

    private var displayedProgress: Double {
        previewProcessingProgress ?? flow.progress ?? 0
    }

    private var displayedStep: VideoProcessor.ProcessingStep {
        previewProcessingStep ?? flow.step ?? .idle
    }

    var body: some View {
        ZStack {
            CoachScreenBackground()
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("VideoImport.BackgroundCanvas")

            if flow.isPreparing {
                VStack(spacing: 16) {
                    ProgressView().accessibilityHidden(true)
                    Text("Getting your video ready").font(.title2.bold())
                    Button("Cancel", action: cancelAndDismiss)
                        .buttonStyle(CoachPrimaryButtonStyle())
                }
                .padding(20)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("VideoImport.Preparation")
            } else if isShowingProcessing {
                processingView
                    .transition(.opacity)
            } else {
                selectionView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(CoachTheme.Motion.standard, value: isShowingProcessing)
        .overlay(alignment: .topTrailing) {
            if !isShowingProcessing {
                CoachCloseButton { dismiss() }
                    .padding(.top, 20)
                    .padding(.trailing, 14)
            }
        }
        .interactiveDismissDisabled(isShowingProcessing)
        .onChange(of: selectedItem) { _, newItem in
            guard let newItem else { return }
            beginImport { try await importedVideoURL(from: newItem) }
        }
        .onAppear {
            if let previewTransfer { beginImport(receiveCopy: previewTransfer) }
        }
        .onDisappear { cancelImport() }
        .alert("Couldn't use that video", isPresented: $showingError) {
            Button("OK") { selectedItem = nil }
        } message: {
            if let errorMessage = errorMessage {
                Text(errorMessage)
            }
        }
    }

    /// How to film it. Three lines at most, so they get read.
    private var filmingTips: [(title: String, detail: String)] {
        let angle: String
        switch movementType {
        case .muayThai: angle = technique?.captureTip ?? "From the side or a slight angle. One kind of strike in each clip."
        case .running: angle = "From the side, with the camera held still."
        default: angle = "From the side, at hip height."
        }
        return [
            ("Whole body in frame", "Head to feet, the whole time."),
            ("Right angle", angle),
            ("Start to finish", movementType == .running ? "At least five seconds of running." : "Include every rep from start to end."),
        ]
    }

    private var subtitleContext: String {
        if movementType == .muayThai {
            let techLabel = technique?.displayName ?? "Any strike"
            if let stance = fightStance, stance != .unknown {
                return "\(movementType.displayName), \(techLabel), \(stance.displayName)"
            }
            return "\(movementType.displayName), \(techLabel)"
        }
        return movementType.displayName
    }

    // MARK: - Selection View

    private var selectionView: some View {
        OnboardingPage {
            VStack(alignment: .leading, spacing: 6) {
                Text(subtitleContext)
                    .font(.subheadline)
                    .foregroundColor(CoachTheme.Palette.muted)
                    .padding(.trailing, 48)
                CoachHeadline(text: "Choose a clip", size: 56)
            }
            VStack(spacing: 0) {
                ForEach(filmingTips, id: \.title) { tip in
                    CoachRow(title: tip.title, detail: tip.detail)
                }
            }
        } actions: {
            PhotosPicker(
                selection: $selectedItem,
                matching: .videos,
                photoLibrary: .shared()
            ) {
                Text("Open Photos")
            }
            .buttonStyle(CoachPrimaryButtonStyle())
        }
    }

    // MARK: - Processing View

    private var processingView: some View {
        // White on the video's own picture in both modes, or plain when there is no picture yet.
        let ink = firstFrame == nil ? CoachTheme.Palette.ink : Color.white
        return VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text("\(Int((displayedProgress * 100).rounded()))%")
                .coachDisplay(120)
                .monospacedDigit()
                .foregroundColor(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(processingStepText)
                .font(.title2.weight(.bold))
                .foregroundColor(ink)
            Text("The video stays on this phone.")
                .font(.body)
                .foregroundColor(ink.opacity(0.7))
                .padding(.top, 4)

            GeometryReader { geometry in
                Capsule()
                    .fill(ink.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(ink)
                            .frame(width: geometry.size.width * min(1, max(0, displayedProgress)))
                    }
            }
            .frame(height: 5)
            .padding(.top, 24)
            .accessibilityHidden(true)

            Button("Cancel", action: cancelAndDismiss)
            .font(.headline)
            .foregroundColor(ink)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .padding(.top, 12)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            if let firstFrame {
                // In an overlay, so a wide picture cannot make the screen wider.
                Color.black
                    .overlay {
                        Image(uiImage: firstFrame)
                            .resizable()
                            .scaledToFill()
                    }
                    .overlay {
                        LinearGradient(
                            colors: [.black.opacity(0.1), .black.opacity(0.9)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                    }
                    .clipped()
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("VideoImport.ProcessingView")
    }

    private var processingStepText: String {
        switch displayedStep {
        case .idle, .validating:
            return "Getting your video ready"
        case .extractingFrames:
            return "Following your movement"
        case .analyzingPoses:
            return "Checking your form"
        case .complete:
            return "Done"
        }
    }

    // MARK: - Video Processing

    @MainActor private func cancelImport() {
        flow.reset()
        importTask?.cancel()
        importTask = nil
    }

    @MainActor private func cancelAndDismiss() {
        cancelImport()
        dismiss()
    }

    @MainActor private func beginImport(receiveCopy: @escaping @MainActor () async throws -> URL) {
        importTask?.cancel()
        let id = flow.begin()
        firstFrame = nil
        errorMessage = nil
        showingError = false
        importTask = Task { @MainActor in
            await flow.run(id, receiveCopy: receiveCopy,
                moveCopy: VideoStorage.importToPermanentStorage,
                thumbnail: { await Self.firstFrame(of: $0) },
                analyze: { videoURL, frame in
                    firstFrame = frame
                    let processor = VideoProcessor()
                    return try await processor.processVideo(videoURL, movementType: movementType,
                        technique: technique, fightStance: fightStance) { value in
                        flow.report(value, step: processor.currentStep, for: id)
                    }
                }, commit: { recording in
                    let session = Session(
                        movementType: recording.movementType,
                        technique: recording.technique,
                        fightStance: recording.fightStance,
                        videoURL: recording.videoURL,
                        timestamp: recording.timestamp,
                        poseData: recording.poseData.map { $0.showNobody ? [] : $0 },
                        isRecordedLive: false
                    )
                    sessionManager.addSession(session)
                    CoachHaptics.success()
                    onVideoProcessed(recording)
                    onSessionCreated(session)
                }, failed: { error in
                    selectedItem = nil // allow picking the same asset after a failure
                    errorMessage = error.localizedDescription
                    showingError = true
                })
        }
    }

    private static func firstFrame(of url: URL) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1400, height: 1400)
        guard let frame = try? await generator.image(at: .zero) else { return nil }
        return UIImage(cgImage: frame.image)
    }

    private func importedVideoURL(from item: PhotosPickerItem) async throws -> URL {
        if let movie = try? await item.loadTransferable(type: ImportedVideoFile.self) {
            return movie.url
        }

        try Task.checkCancellation()
        guard let data = try await item.loadTransferable(type: Data.self) else {
            throw VideoImportError.failedToLoadVideo
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        try Task.checkCancellation()
        try data.write(to: tempURL, options: .atomic)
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
            return "Photos didn't hand over the video. Try again, or pick another one."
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
}

// Runs altered copies of the test clips through the app's own pose code on a Mac and
// reports what changed. Built by run.sh. Reads clips, writes only its own results.
import AVFoundation
import CoreImage
import Foundation
import ImageIO

typealias Person = [PoseKeypoint]
let context = CIContext(options: [.cacheIntermediates: false])
let fps = 30.0

struct Clip { let id: String; let file: String; let expected: Int; let movement: MovementType; let technique: MuayThaiTechnique? }
let clips: [Clip] = [
    Clip(id: "test_case_1", file: "test_case_1.MOV", expected: 4, movement: .squat, technique: nil),
    Clip(id: "squat_side", file: "front_squat/iphone/side_view.mov", expected: 3, movement: .squat, technique: nil),
    Clip(id: "squat_front", file: "front_squat/iphone/front_view.mov", expected: 3, movement: .squat, technique: nil),
    Clip(id: "squat_diagonal", file: "front_squat/iphone/diagonal_view.mov", expected: 3, movement: .squat, technique: nil),
    Clip(id: "jab_only", file: "jab_only.mov", expected: 7, movement: .muayThai, technique: .jab),
    // Read once each to see how much of an ordinary clip shows the body.
    Clip(id: "jab_clean", file: "jab_clean_orthodox.mov", expected: 8, movement: .muayThai, technique: .jab),
    Clip(id: "jab_archer", file: "jab_archer_error.mov", expected: 4, movement: .muayThai, technique: .jab),
    Clip(id: "jab_lead_drop", file: "jab_lead_hand_drop.mov", expected: 5, movement: .muayThai, technique: .jab),
    Clip(id: "jab_rear_drop", file: "jab_rear_hand_drop.mov", expected: 9, movement: .muayThai, technique: .jab),
    Clip(id: "jab_lean", file: "jab_lean_forward.mov", expected: 0, movement: .muayThai, technique: .jab),
    Clip(id: "jab_push", file: "jab_pushing_punches.mov", expected: 0, movement: .muayThai, technique: .jab),
    Clip(id: "cross_clean", file: "cross_clean_orthodox.mov", expected: 0, movement: .muayThai, technique: .cross),
    Clip(id: "cross_arm", file: "cross_arm_only.mov", expected: 0, movement: .muayThai, technique: .cross),
    Clip(id: "cross_reach", file: "cross_overreach.mov", expected: 0, movement: .muayThai, technique: .cross),
    Clip(id: "round_right", file: "right_round_kick.mov", expected: 0, movement: .muayThai, technique: .roundhouseKick),
    Clip(id: "round_clean", file: "roundhouse_clean.mov", expected: 0, movement: .muayThai, technique: .roundhouseKick),
    Clip(id: "round_hip", file: "roundhouse_no_hip_turn.mov", expected: 0, movement: .muayThai, technique: .roundhouseKick),
    Clip(id: "round_arm", file: "roundhouse_static_arm.mov", expected: 0, movement: .muayThai, technique: .roundhouseKick),
    Clip(id: "cross_only", file: "cross_only.mov", expected: 6, movement: .muayThai, technique: .cross),
]

/// How one altered copy is made and read.
struct Variant {
    let name: String
    /// Changes the upright picture. The result's extent must start at (0, 0).
    var edit: (CIImage, Int) -> CIImage = { image, _ in image }
    /// Altered position (0...1, y up) back to the original picture.
    var back: (CGPoint) -> CGPoint = { $0 }
    var mirrored = false
    /// What Vision is told about the picture.
    var told: CGImagePropertyOrientation = .up
    /// The recording path: full size, one frame at a time. Otherwise the import path.
    var live = false
    var everyNth = 1
    /// Width / height handed to the squat analyzer. nil: the edited picture's.
    var analysisAspect: Double? = nil
    /// Don't compare joints with the original (sideways pictures read as upright).
    var compare = true
    /// Save the edited pictures as a video with this stored turn, then read that file as an import.
    var file: CGAffineTransform? = nil
}
func m(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGAffineTransform { CGAffineTransform(a: a, b: b, c: c, d: d, tx: 0, ty: 0) }

func flat(_ image: CIImage) -> CIImage {
    image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
}
func filter(_ image: CIImage, _ name: String, _ values: [String: Any]) -> CIImage {
    image.applyingFilter(name, parameters: values).cropped(to: image.extent)
}
func grain(_ image: CIImage, _ frame: Int, _ amount: Double) -> CIImage {
    let noise = CIFilter(name: "CIRandomGenerator")!.outputImage!
        .transformed(by: CGAffineTransform(translationX: CGFloat(-(frame * 37) % 400), y: CGFloat(-(frame * 91) % 400)))
        .applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: amount, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: amount, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: amount, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
        .cropped(to: image.extent)
    return noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: image]).cropped(to: image.extent)
}
func shake(_ image: CIImage, _ frame: Int, _ size: Double) -> CIImage {
    let t = Double(frame) / fps, w = Double(image.extent.width), h = Double(image.extent.height)
    let dx = size * w * (sin(11 * t) + 0.6 * sin(23 * t)), dy = size * h * (sin(13 * t + 1) + 0.6 * sin(19 * t))
    let move = CGAffineTransform(translationX: w / 2 + dx, y: h / 2 + dy)
        .rotated(by: size * 1.2 * sin(9 * t)).translatedBy(x: -w / 2, y: -h / 2)
    return image.clampedToExtent().transformed(by: move).cropped(to: image.extent)
}
func jpeg(_ image: CIImage, _ quality: Double) -> CIImage {
    let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): quality]
    guard let data = context.jpegRepresentation(of: image, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: options) else { return image }
    return CIImage(data: data) ?? image
}
func tiny(_ image: CIImage, width: Double) -> CIImage {
    let k = width / Double(image.extent.width)
    let small = flat(image.transformed(by: CGAffineTransform(scaleX: k, y: k)))
    let r = CGRect(x: 0, y: 0, width: floor(small.extent.width), height: floor(small.extent.height))
    // Rendered, so the detail is really gone.
    guard let cg = context.createCGImage(small, from: r) else { return image }
    return CIImage(cgImage: cg)
}
func render(_ image: CIImage) -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    let attributes = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as [CFString: Any]
    CVPixelBufferCreate(nil, Int(image.extent.width.rounded(.down)), Int(image.extent.height.rounded(.down)), kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer)
    if let buffer { context.render(image, to: buffer) }
    return buffer
}

func swapSide(_ name: String) -> String {
    name.hasPrefix("left") ? "right" + name.dropFirst(4) : name.hasPrefix("right") ? "left" + name.dropFirst(5) : name
}
func percentile(_ values: [Double], _ p: Double) -> Double {
    values.isEmpty ? -1 : values.sorted()[min(values.count - 1, Int(Double(values.count) * p))]
}

/// Crops placed from where the person is in the original clip.
struct Box { var ankleTop = 0.0, shoulderTop = 1.0, hipX = 0.5 }

func variants(_ clip: Clip, aspect: Double, box: Box) -> [Variant] {
    var list = [Variant(name: "original")]
    list.append(Variant(name: "mirrored", edit: { i, _ in flat(i.transformed(by: CGAffineTransform(scaleX: -1, y: 1))) }, back: { CGPoint(x: 1 - $0.x, y: $0.y) }, mirrored: true))
    list.append(Variant(name: "dim (-3 stops)", edit: { i, _ in filter(i, "CIExposureAdjust", ["inputEV": -3.0]) }))
    list.append(Variant(name: "very dim + grain (-5)", edit: { i, f in grain(filter(i, "CIExposureAdjust", ["inputEV": -5.0]), f, 0.06) }))
    list.append(Variant(name: "overexposed (+2)", edit: { i, _ in filter(i, "CIExposureAdjust", ["inputEV": 2.0]) }))
    list.append(Variant(name: "shaky", edit: { i, f in shake(i, f, 0.015) }, compare: false))
    list.append(Variant(name: "very shaky", edit: { i, f in shake(i, f, 0.04) }, compare: false))
    list.append(Variant(name: "blurred", edit: { i, _ in i.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: ["inputRadius": Double(i.extent.width) / 90]).cropped(to: i.extent) }))
    list.append(Variant(name: "heavy compression", edit: { i, _ in jpeg(i, 0.02) }))
    list.append(Variant(name: "tiny (160 px wide)", edit: { i, _ in tiny(i, width: 160) }))
    for size in [0.8, 0.7, 0.6, 0.5, 0.4, 0.3] {
        let margin = (1 - size) / 2
        list.append(Variant(name: "person \(Int(size * 100))% size", edit: { i, _ in
            let small = i.transformed(by: CGAffineTransform(scaleX: size, y: size)).transformed(by: CGAffineTransform(translationX: i.extent.width * margin, y: i.extent.height * margin))
            return small.composited(over: CIImage(color: CIColor(red: 0.35, green: 0.35, blue: 0.35)).cropped(to: i.extent)).cropped(to: i.extent)
        }, back: { CGPoint(x: ($0.x - margin) / size, y: ($0.y - margin) / size) }))
    }
    func crop(_ name: String, _ r: CGRect) -> Variant {
        Variant(name: name, edit: { i, _ in
            let w = i.extent.width, h = i.extent.height
            return flat(i.cropped(to: CGRect(x: (r.minX * w).rounded(), y: (r.minY * h).rounded(), width: (r.width * w).rounded(), height: (r.height * h).rounded())))
        }, back: { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) })
    }
    list.append(crop("feet cut off", CGRect(x: 0, y: box.ankleTop, width: 1, height: 1 - box.ankleTop)))
    list.append(crop("head cut off", CGRect(x: 0, y: 0, width: 1, height: box.shoulderTop)))
    list.append(crop("half the body cut off", CGRect(x: 0, y: 0, width: box.hipX, height: 1)))

    // Changes nobody would notice. The result should not move.
    for (x, y) in [(0.01, 0.0), (-0.01, 0.0), (0.0, 0.01), (0.0, -0.01)] {
        list.append(Variant(name: "nudged \(x) \(y)", edit: { i, _ in
            i.clampedToExtent().transformed(by: CGAffineTransform(translationX: i.extent.width * x, y: i.extent.height * y)).cropped(to: i.extent)
        }, back: { CGPoint(x: $0.x - x, y: $0.y - y) }))
    }
    for ev in [-0.3, 0.3] { list.append(Variant(name: "nudged light \(ev)", edit: { i, _ in filter(i, "CIExposureAdjust", ["inputEV": ev]) })) }
    // The lines drawn while filming: full size, one frame at a time, from the sensor's sideways picture.
    list.append(Variant(name: "live lines, turned upright", edit: { i, _ in flat(i.oriented(.left)) }, told: .right, live: true, analysisAspect: aspect))
    list.append(Variant(name: "live lines, sideways (old)", edit: { i, _ in flat(i.oriented(.left)) }, live: true, analysisAspect: aspect, compare: false))
    // Real video files whose pixels lie on their side, with the turn stored in the file, as cameras save them.
    let files: [(String, CGAffineTransform, CGImagePropertyOrientation)] = [
        ("90 right (phone upright)", m(0, 1, -1, 0), .left), ("90 left", m(0, -1, 1, 0), .right), ("180", m(-1, 0, 0, -1), .down),
        ("mirrored", m(-1, 0, 0, 1), .upMirrored), ("mirrored 180", m(1, 0, 0, -1), .downMirrored),
        ("mirrored + 90 (a)", m(0, 1, 1, 0), .leftMirrored), ("mirrored + 90 (b)", m(0, -1, -1, 0), .rightMirrored)]
    for (name, transform, undo) in files {
        list.append(Variant(name: "saved file, \(name)", edit: { i, _ in flat(i.oriented(undo)) }, file: transform))
    }
    return list
}

/// AUTO=1: no technique or stance picked, so the app has to tell the strikes apart.
let automatic = ProcessInfo.processInfo.environment["AUTO"] == "1"
func score(_ poses: [PoseDetectionResult], _ clip: Clip, aspect: Double, url: URL) async -> [String: Any] {
    if clip.movement == .squat {
        // The live crash with 5 to 9 usable poses would stop the run.
        guard poses.filter({ PoseAnalysisHelpers.hasSameSideHipAndKnee($0, minConfidence: 0.3) }).count >= 40 else { return ["error": "under 40 usable poses"] }
        guard PoseNormalizer.normalize(poses.filter { PoseAnalysisHelpers.hasSameSideHipAndKnee($0, minConfidence: 0.3) }, aspect: aspect).count >= 10 else { return ["error": "under 10 usable poses with feet"] }
        switch SquatAnalyzer.analyzeFullSequence(poses, videoAspect: aspect) {
        case .failure(let error): return ["error": "\(error)"]
        case .success(let r):
            return ["score": r.overallScore, "count": r.reps.count, "full": r.reps.filter(\.isFullRep).count, "view": r.cameraAngle?.rawValue ?? "-",
                    "atDepth": r.reps.filter { rep in r.depthMetrics.contains { $0.repNumber == rep.repNumber && $0.isAtDepth } }.count,
                    "issues": r.feedback.map { "\($0.issueKind?.rawValue ?? "-"):\($0.severity.rawValue):\($0.repNumber ?? 0)" },
                    "bottoms": r.reps.map { $0.bottomTime - (poses.first?.timestamp.timeIntervalSince1970 ?? 0) }]
        }
    }
    let recording = MovementRecording(movementType: clip.movement, technique: automatic ? nil : clip.technique, fightStance: automatic ? nil : .orthodox, videoURL: url, duration: Double(poses.count) / fps, poseData: poses)
    do {
        let r = try await PoseBasedAnalysisService().analyzeMovement(recording)
        // Which strike the app thinks each one is, when it has to work that out.
        let found = automatic ? MuayThaiComboDetector.detect(poses: MuayThaiAnalyzer.enlargedIfFarAway(poses), preferredStance: nil, aspect: aspect)?.attempts ?? [] : []
        let kinds = Dictionary(grouping: found, by: \.technique.rawValue).map { "\($0.key) \($0.value.count)" }.sorted().joined(separator: ", ")
        return ["score": r.reliableScore ?? -1, "count": r.analysisSummary?.totalUnits ?? -1, "view": kinds, "issues": r.feedback.map { "\($0.issueKind?.rawValue ?? "-"):\($0.severity.rawValue)" }]
    } catch { return ["error": "\(error)"] }
}

let arguments = CommandLine.arguments   // videos folder, results folder, clip id
let folder = URL(fileURLWithPath: arguments[1]), results = URL(fileURLWithPath: arguments[2])
// FILE=<path> reads another video than the clip's own, as the same kind of movement.
let clip = clips.first { $0.id == arguments[3] }!
let url = ProcessInfo.processInfo.environment["FILE"].map { URL(fileURLWithPath: $0) } ?? folder.appendingPathComponent(clip.file)
let asset = AVURLAsset(url: url)
let track = try await asset.loadTracks(withMediaType: .video).first!
let duration = CMTimeGetSeconds(try await asset.load(.duration))
let transform = try await track.load(.preferredTransform)
let upright = VideoProcessingHelpers.visionOrientation(forPreferredTransform: transform)
let aspect = VideoProcessingHelpers.displayAspectRatio(naturalSize: try await track.load(.naturalSize), preferredTransform: transform)!

/// Writes the edited pictures to a file with the turn stored in it.
func save(_ v: Variant, _ turn: CGAffineTransform) async throws -> URL {
    let out = results.appendingPathComponent("\(clip.id)-turned.mov")
    try? FileManager.default.removeItem(at: out)
    let reader = try VideoFrameReader(asset: asset, videoTrack: track)
    let writer = try AVAssetWriter(outputURL: out, fileType: .mov)
    var input: AVAssetWriterInput?, adaptor: AVAssetWriterInputPixelBufferAdaptor?
    try await reader.forEachUniformSample(durationSeconds: duration, targetFPS: fps) { index, buffer in
        guard let buffer, let picture = render(v.edit(flat(CIImage(cvPixelBuffer: buffer).oriented(upright)), index)) else { return }
        if input == nil {
            let w = CVPixelBufferGetWidth(picture), h = CVPixelBufferGetHeight(picture)
            let new = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000]])
            // Shifted so the displayed picture starts at (0, 0).
            let shown = CGRect(x: 0, y: 0, width: w, height: h).applying(turn)
            var full = turn; full.tx = -shown.minX; full.ty = -shown.minY
            new.transform = full
            adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: new, sourcePixelBufferAttributes: nil)
            writer.add(new); input = new
            guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            writer.startSession(atSourceTime: .zero)
        }
        while !input!.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
        guard adaptor!.append(picture, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps))) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }
    input?.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    return out
}

/// Reads a saved file with the app's own import code. `shownWrong` is how far joints read this way
/// are from joints read from the picture a video player shows, in body sizes.
func importFile(_ file: URL) async throws -> (poses: [PoseDetectionResult], aspect: Double, shownWrong: Double) {
    let asset = AVURLAsset(url: file), track = try await asset.loadTracks(withMediaType: .video).first!
    let transform = try await track.load(.preferredTransform), duration = CMTimeGetSeconds(try await asset.load(.duration))
    let shape = VideoProcessingHelpers.displayAspectRatio(naturalSize: try await track.load(.naturalSize), preferredTransform: transform) ?? 1
    let poses = try await VideoPoseReader.poses(in: asset, duration: duration) { _ in }
    let extractor = PoseExtractor()
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
    var gaps: [Double] = []
    for index in stride(from: 15, to: poses.count, by: max(1, poses.count / 12)) {
        guard let shown = try? await generator.image(at: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps))).image,
              let buffer = render(CIImage(cgImage: shown)) else { continue }
        let mine = joints(poses[index])
        // The person whose joints are nearest, so someone in the background does not count.
        let options = extractor.extractPeople(pixelBuffer: buffer, orientation: .up).map { person -> Double in
            let theirs = joints(PoseDetectionResult(keypoints: person, frameIndex: 0))
            return percentile(mine.compactMap { name, p in theirs[name].map { hypot(Double($0.x - p.x) * shape, Double($0.y - p.y)) / bodySize } }, 0.5)
        }.filter { $0 >= 0 }
        if let nearest = options.min() { gaps.append(nearest) }
    }
    return (poses, shape, percentile(gaps, 0.5))
}

func extract(_ v: Variant) async throws -> (poses: [PoseDetectionResult], aspect: Double, people: Double) {
    if let turn = v.file {
        let file = try await save(v, turn)
        defer { try? FileManager.default.removeItem(at: file) }
        let read = try await importFile(file)
        shownWrong = read.shownWrong
        return (read.poses, read.aspect, 0)   // the import code doesn't say how many people it saw
    }
    shownWrong = nil
    let reader = try VideoFrameReader(asset: asset, videoTrack: track)
    let extractor = PoseExtractor()
    var frames: [[Person]] = [], numbers: [Int] = [], picked: [Person] = [], tracker = LiveSubjectTracker(), shape = aspect
    try await reader.forEachUniformSample(durationSeconds: duration, targetFPS: fps) { index, buffer in
        guard index % v.everyNth == 0 else { return }
        try autoreleasepool {
            numbers.append(index)
            guard let buffer else { frames.append([]); picked.append([]); return }
            let image = v.edit(flat(CIImage(cvPixelBuffer: buffer).oriented(upright)), index)
            guard let out = render(image) else { throw CocoaError(.featureUnsupported) }
            let quarter = [.left, .right, .leftMirrored, .rightMirrored].contains(v.told)
            let w = Double(CVPixelBufferGetWidth(out)), h = Double(CVPixelBufferGetHeight(out))
            shape = quarter ? h / w : w / h
            let input = v.live ? out : (VideoProcessingHelpers.downscalePixelBuffer(out, maxWidth: 640, maxHeight: 480) ?? out)
            let people = extractor.extractPeople(pixelBuffer: input, orientation: v.told)
            frames.append(people)
            if v.live { picked.append(tracker.pick(from: people, aspectRatio: shape, at: Double(index) / fps).map { people[$0] } ?? []) }
        }
    }
    let chosen = v.live ? picked : SubjectTracker.mainSubject(in: frames, aspectRatio: shape, frameRate: fps)
    let poses = chosen.enumerated().map { PoseDetectionResult(keypoints: $1, frameIndex: numbers[$0], timestamp: Date(timeIntervalSince1970: Double(numbers[$0]) / fps)) }
    return (poses, v.analysisAspect ?? shape, Double(frames.map(\.count).reduce(0, +)) / Double(max(1, frames.count)))
}

func joints(_ pose: PoseDetectionResult, _ v: Variant? = nil) -> [String: CGPoint] {
    Dictionary(pose.keypoints.filter { $0.confidence >= 0.3 }.map { k in
        guard let v else { return (k.name, k.position) }
        return (v.mirrored ? swapSide(k.name) : k.name, v.back(k.position))
    }, uniquingKeysWith: { a, _ in a })
}

var base: [Int: [String: CGPoint]] = [:]
var bodySize = 1.0
var box = Box()
var rows: [[String: Any]] = []
/// COVERAGE=1: how much of the clip and of each rep shows the joints that a squat score needs, in percent of frames.
func coverage(_ poses: [PoseDetectionResult], aspect: Double) -> [String] {
    if clip.movement != .squat {
        // The joints and limits that MuayThaiAnalyzer's check uses.
        let names = ["nose"] + ["Shoulder", "Hip", "Knee", "Ankle"].flatMap { ["left" + $0, "right" + $0] }
        let visible = poses.indices.filter { i in
            names.filter { (PoseAnalysisHelpers.extractKeypoint($0, from: poses[i])?.confidence ?? 0) >= 0.2 }.count >= 6
        }
        let torsos = poses.compactMap { pose -> Double? in
            func at(_ name: String) -> CGPoint? { PoseAnalysisHelpers.extractKeypoint(name, from: pose).flatMap { $0.confidence >= 0.2 ? $0.position : nil } }
            guard let ls = at("leftShoulder"), let rs = at("rightShoulder"), let lh = at("leftHip"), let rh = at("rightHip") else { return nil }
            return hypot(Double(ls.x + rs.x - lh.x - rh.x) / 2, Double(ls.y + rs.y - lh.y - rh.y) / 2)
        }.sorted()
        var out = ["    body visible: clip \(Int(100 * Double(visible.count) / Double(max(1, poses.count)))), first to last \(Int(100 * MuayThaiAnalyzer.steadyVisibility(visible)))"]
        out.append("    torso \(torsos.isEmpty ? "-" : String(format: "%.3f", torsos[torsos.count / 2]))")
        if let technique = clip.technique {
            // The analyzer alone, without the step that enlarges people filmed from far away.
            let r = MuayThaiAnalyzer.analyze(poses: poses, technique: technique, fightStance: .orthodox)
            out.append("    not enlarged: \(r.analysisSummary?.totalUnits ?? -1) strikes, score \(Int(r.score.rounded())), \(r.feedback.compactMap { $0.issueKind?.rawValue }.joined(separator: ", "))")
        }
        return out
    }
    guard case .success(let r) = SquatAnalyzer.analyzeFullSequence(poses, videoAspect: aspect) else { return [] }
    func has(_ pose: PoseDetectionResult, _ name: String) -> Bool { (PoseAnalysisHelpers.extractKeypoint(name, from: pose)?.confidence ?? 0) >= 0.3 }
    func all(_ pose: PoseDetectionResult, _ side: String, _ parts: [String]) -> Bool { parts.allSatisfy { has(pose, side + $0) } }
    let leg = ["Hip", "Knee", "Ankle"]
    let tests: [(String, (PoseDetectionResult) -> Bool)] = [
        ("hip+knee", { all($0, "left", ["Hip", "Knee"]) || all($0, "right", ["Hip", "Knee"]) }),
        ("leg", { all($0, "left", leg) || all($0, "right", leg) }), ("legL", { all($0, "left", leg) }), ("legR", { all($0, "right", leg) }),
        ("shoulder", { has($0, "leftShoulder") || has($0, "rightShoulder") }), ("neck", { has($0, "neck") }),
        ("leg+anyShoulder", { p in (all(p, "left", leg) || all(p, "right", leg)) && (has(p, "leftShoulder") || has(p, "rightShoulder")) }),
        ("leg+ownShoulder", { all($0, "left", leg + ["Shoulder"]) || all($0, "right", leg + ["Shoulder"]) }),
        ("hip+knee+anyShoulder", { p in (all(p, "left", ["Hip", "Knee"]) || all(p, "right", ["Hip", "Knee"])) && (has(p, "leftShoulder") || has(p, "rightShoulder")) })]
    func line(_ title: String, _ part: [PoseDetectionResult]) -> String {
        "    \(title) (\(part.count) frames): " + tests.map { name, test in "\(name) \(Int((100 * Double(part.filter(test).count) / Double(max(1, part.count))).rounded()))" }.joined(separator: ", ")
    }
    return [line("clip", poses)] + r.reps.map { rep in
        line("rep \(rep.repNumber)", poses.filter { (rep.startTime...rep.endTime).contains($0.timestamp.timeIntervalSince1970) })
    }
}

var shownWrong: Double?
var lines = ["== \(clip.id), expected \(clip.expected), aspect \(String(format: "%.2f", aspect)), \(String(format: "%.1f", duration)) s"]
let only = ProcessInfo.processInfo.environment["ONLY"]
let count = variants(clip, aspect: aspect, box: box).count
for number in 0..<count {
    let v = variants(clip, aspect: aspect, box: box)[number]
    if number > 0, let only, !v.name.contains(only) { continue }
    let (poses, shape, people) = try await extract(v)
    if number == 0 {
        for pose in poses { base[pose.frameIndex] = joints(pose) }
        func all(_ names: [String], _ axis: (CGPoint) -> CGFloat) -> [Double] { base.values.flatMap { j in names.compactMap { j[$0].map { Double(axis($0)) } } } }
        let ankles = all(["leftAnkle", "rightAnkle"], \.y), heads = all(["leftShoulder", "rightShoulder"], \.y)
        box = Box(ankleTop: min(0.6, percentile(ankles, 0.95) + 0.02), shoulderTop: min(1, percentile(heads, 0.95) + 0.01), hipX: percentile(all(["leftHip", "rightHip"], \.x), 0.5))
        bodySize = max(0.1, percentile(heads, 0.95) - percentile(ankles, 0.05))
    }
    var errors: [Double] = [], lost = 0, total = 0, swapped = 0, pairs = 0
    for pose in poses {
        guard let truth = base[pose.frameIndex], !truth.isEmpty else { continue }
        let mine = joints(pose, v)
        func gap(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(Double(a.x - b.x) * aspect, Double(a.y - b.y)) / bodySize }
        for (name, point) in truth {
            total += 1
            guard let p = mine[name] else { lost += 1; continue }
            errors.append(gap(p, point))
        }
        for part in ["Knee", "Ankle"] {
            if let a = truth["left" + part], let b = truth["right" + part], let c = mine["left" + part], let d = mine["right" + part], gap(a, b) > 0.05 {
                pairs += 1
                if gap(a, d) + gap(b, c) < gap(a, c) + gap(b, d) { swapped += 1 }
            }
        }
    }
    let seen = poses.filter { !$0.keypoints.isEmpty }.count
    let legs = poses.filter { PoseAnalysisHelpers.hasSameSideHipAndKnee($0, minConfidence: 0.3) }.count
    var row: [String: Any] = ["clip": clip.id, "variant": v.name, "expected": clip.expected, "frames": poses.count, "people": people,
                              "seen": Double(seen) / Double(max(1, poses.count)), "legs": Double(legs) / Double(max(1, poses.count))]
    if v.compare {
        row["lost"] = Double(lost) / Double(max(1, total)); row["medianError"] = percentile(errors, 0.5)
        row["over10"] = Double(errors.filter { $0 > 0.1 }.count) / Double(max(1, errors.count)); row["swapped"] = Double(swapped) / Double(max(1, pairs))
    }
    print("##### \(v.name)")
    row["result"] = await score(poses, clip, aspect: shape, url: url)
    rows.append(row)
    func short(_ value: Any?) -> String {
        guard let r = value as? [String: Any] else { return "" }
        if let e = r["error"] { return "ERR \("\(e)".prefix(60))" }
        let issues = Dictionary(grouping: r["issues"] as? [String] ?? [], by: { $0.split(separator: ":").prefix(2).joined(separator: ":") }).map { "\($0.key)x\($0.value.count)" }.sorted().joined(separator: ",")
        return "n=\(r["count"] ?? "-") score=\(Int((r["score"] as? Double ?? -1).rounded())) \(r["view"] ?? "") full=\(r["full"] ?? "-") deep=\(r["atDepth"] ?? "-") [\(issues)]"
    }
    func pc(_ key: String) -> String { (row[key] as? Double).map { "\(Int(($0 * 100).rounded()))" } ?? "-" }
    lines.append("\(v.name) | seen \(pc("seen")) legs \(pc("legs")) lost \(pc("lost")) err \(pc("medianError")) over10 \(pc("over10")) LRswap \(pc("swapped")) ppl \(String(format: "%.1f", people))\(shownWrong.map { " vsPlayer \(Int(($0 * 100).rounded()))" } ?? "") | \(short(row["result"]))")
    if ProcessInfo.processInfo.environment["COVERAGE"] == "1" { lines += coverage(poses, aspect: shape) }
    try lines.joined(separator: "\n").write(to: results.appendingPathComponent("\(clip.id).txt"), atomically: true, encoding: .utf8)
    try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]).write(to: results.appendingPathComponent("\(clip.id).json"))
    FileHandle.standardError.write(Data("\(clip.id) \(number + 1)/\(count) \(v.name)\n".utf8))
}

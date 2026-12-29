import AVFoundation

// Stand-ins for SwiftUI, Combine and the parts of the app that read video files.

protocol ObservableObject: AnyObject {}

@propertyWrapper struct Published<Value> {
    var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
}

struct Path {
    mutating func move(to point: CGPoint) {}
    mutating func addLine(to point: CGPoint) {}
}

class VideoProcessor {
    func processVideo(_ url: URL, movementType: MovementType, technique: MuayThaiTechnique? = nil,
                      fightStance: FightStance? = nil, progressHandler: ((Double) -> Void)? = nil) async throws -> MovementRecording {
        throw CocoaError(.featureUnsupported)
    }
}

public enum VideoProcessingHelpers {
    /// Test videos are replaced by a line of text that starts with their shape. See package.py.
    static func displayAspectRatio(of asset: AVAsset) async -> Double? {
        guard let url = (asset as? AVURLAsset)?.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.split(separator: " ").first.flatMap { Double($0) }
    }
}

@_exported import CoreGraphics

public class AVAsset {}

public class AVURLAsset: AVAsset {
    public let url: URL
    public init(url: URL) { self.url = url }
}

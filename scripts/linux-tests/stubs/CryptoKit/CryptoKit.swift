import Foundation

/// Test videos are replaced by a line of text, "<width / height> <SHA-256>", written by
/// package.py. The tests hash them to check that saved poses belong to the video.
public enum SHA256 {
    public static func hash(data: Data) -> [UInt8] {
        guard let hex = String(data: data, encoding: .utf8)?.split(separator: " ").last, hex.count == 64 else { return [] }
        return stride(from: 0, to: 64, by: 2).compactMap { UInt8(hex.dropFirst($0).prefix(2), radix: 16) }
    }
}

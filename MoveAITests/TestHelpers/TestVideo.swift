import AVFoundation
import CoreGraphics
import XCTest

/// Small made-up videos, for tests that need a real file.
enum TestVideo {
    /// A black video at 30 frames per second.
    static func write(size: CGSize, seconds: Double) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width,
            kCVPixelBufferHeightKey as String: size.height
        ])
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<Int(seconds * 30) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try XCTUnwrap(adaptor.pixelBufferPool), &buffer)
            let picture = try XCTUnwrap(buffer)
            CVPixelBufferLockBaseAddress(picture, [])
            memset(CVPixelBufferGetBaseAddress(picture), 0, CVPixelBufferGetDataSize(picture))
            CVPixelBufferUnlockBaseAddress(picture, [])
            adaptor.append(picture, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    /// 0 (black) to 1 (white) at a place counted from the top left, 0 to 1.
    static func brightness(of picture: CGImage, x: Double, y: Double) throws -> Double {
        var pixel: UInt8 = 0
        let context = try XCTUnwrap(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let width = Double(picture.width), height = Double(picture.height)
        context.draw(picture, in: CGRect(x: -(x * width).rounded(), y: -((1 - y) * height).rounded(), width: width, height: height))
        return Double(pixel) / 255
    }
}

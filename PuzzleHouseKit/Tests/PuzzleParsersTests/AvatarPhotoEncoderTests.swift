import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import PuzzleVision

@Suite struct AvatarPhotoEncoderTests {

    @Test func encodesAndDownsamplesValidImage() throws {
        let width = 600
        let height = 400
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 0.9, green: 0.4, blue: 0.2, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let cgImage = try #require(context.makeImage())
        let pngBuffer = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            pngBuffer,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))

        let encoded = try #require(AvatarPhotoEncoder.encode(pngBuffer as Data))

        let source = try #require(CGImageSourceCreateWithData(encoded as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)

        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.width > 0 && decoded.width <= AvatarPhotoEncoder.maxPixelDimension)
        #expect(decoded.height > 0 && decoded.height <= AvatarPhotoEncoder.maxPixelDimension)
    }

    @Test func returnsNilForEmptyOrCorruptData() {
        #expect(AvatarPhotoEncoder.encode(Data()) == nil)
        #expect(AvatarPhotoEncoder.encode(Data("not-an-image".utf8)) == nil)
    }
}

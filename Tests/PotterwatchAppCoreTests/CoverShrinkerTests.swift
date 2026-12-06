import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PotterwatchAppCore

/// A real PNG made in memory, shared by the cover tests.
func coverPNG(width: Int = 1200, height: Int = 800) throws -> Data {
    let context = try #require(CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())
    let bytes = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return bytes as Data
}

func coverSize(_ data: Data) throws -> (width: Int, height: Int) {
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    return (image.width, image.height)
}

@Suite struct CoverShrinkerTests {
    @Test func aLargePNGBecomesAJPEGWithASixHundredPixelLongSide() throws {
        let jpeg = try #require(CoverShrinker.jpeg(from: try coverPNG()))
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
        let size = try coverSize(jpeg)
        #expect(size.width == 600)
        #expect(size.height == 400)
    }

    @Test func aSmallImageIsNeverEnlarged() throws {
        let jpeg = try #require(CoverShrinker.jpeg(from: try coverPNG(width: 100, height: 100)))
        let size = try coverSize(jpeg)
        #expect(size.width == 100 && size.height == 100)
    }

    @Test func theCallerCanChooseTheMaximumSize() throws {
        let jpeg = try #require(CoverShrinker.jpeg(from: try coverPNG(), maxPixels: 300, quality: 0.5))
        let size = try coverSize(jpeg)
        #expect(size.width == 300 && size.height == 200)
    }

    @Test func nonImageDataGivesNil() {
        #expect(CoverShrinker.jpeg(from: Data("not an image".utf8)) == nil)
    }
}

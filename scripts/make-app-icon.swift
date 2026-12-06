// Renders docs/icon/icon-1024.svg to a 1024 x 1024 PNG with no alpha channel, for the app icon.
// Usage: swift scripts/make-app-icon.swift <in.svg> <out.png>
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write(Data("usage: make-app-icon.swift <in.svg> <out.png>\n".utf8))
    exit(1)
}
let side = 1024
guard let svg = NSImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    FileHandle.standardError.write(Data("cannot read \(args[1])\n".utf8))
    exit(1)
}
// An sRGB context without alpha: the PNG gets three channels, as App Store icons need.
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
svg.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
NSGraphicsContext.current = nil
let image = context.makeImage()!
let out = URL(fileURLWithPath: args[2])
let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("cannot write \(args[2])\n".utf8))
    exit(1)
}
// Read two pixels back: a corner (graphite) and the middle of the left lens ring (off-white).
let data = context.data!.assumingMemoryBound(to: UInt8.self)
func hex(_ x: Int, _ y: Int) -> String {
    let p = data + y * context.bytesPerRow + x * 4
    return String(format: "#%02X%02X%02X", p[0], p[1], p[2])
}
print("corner \(hex(10, 10)) ring \(hex(240, 524))")

// Run from the repository root on macOS with swift tools/DrawNotes.swift.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func tint(_ hex: UInt32) -> CGColor {
    let parts = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: rgb, components: parts + [1])!
}

func draw(_ size: Int, to file: String, icon: Bool, mac: Bool = false) {
    let alpha: CGImageAlphaInfo = mac || !icon ? .premultipliedLast : .noneSkipLast
    let canvas = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
        bytesPerRow: size * 4, space: rgb, bitmapInfo: alpha.rawValue)!
    let unit = CGFloat(size) / 1024
    canvas.translateBy(x: 0, y: CGFloat(size))
    canvas.scaleBy(x: unit, y: -unit)
    func fill(_ path: CGPath, _ color: UInt32) {
        canvas.addPath(path); canvas.setFillColor(tint(color)); canvas.fillPath()
    }
    func tile(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ r: CGFloat, _ color: UInt32) {
        fill(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                    cornerWidth: r, cornerHeight: r, transform: nil), color)
    }
    func stroke(_ points: [CGPoint], _ color: UInt32, _ width: CGFloat) {
        canvas.setStrokeColor(tint(color)); canvas.setLineWidth(width)
        canvas.setLineJoin(.round); canvas.setLineCap(.round)
        canvas.beginPath(); canvas.addLines(between: points); canvas.strokePath()
    }
    if icon {
        if mac {
            tile(100, 100, 824, 824, 184, 0xFFF2E8)
            canvas.translateBy(x: 100, y: 100); canvas.scaleBy(x: 824/1024, y: 824/1024)
        } else { tile(0, 0, 1024, 1024, 0, 0xFFF2E8) }
    } else {
        canvas.translateBy(x: -102, y: -102); canvas.scaleBy(x: 1.2, y: 1.2)
    }
    canvas.saveGState()
    canvas.translateBy(x: 576, y: 394); canvas.rotate(by: 0.19)
    tile(-290, -194, 580, 388, 60, 0x246B62)
    stroke([CGPoint(x: -240,y: -136),CGPoint(x: -20,y: 30),CGPoint(x: 240,y: -136)],0xBCE7D6,24)
    canvas.restoreGState()
    canvas.translateBy(x: 447, y: 617); canvas.rotate(by: -0.19)
    tile(-328, -225, 656, 450, 69, 0xFFF2E8)
    tile(-308, -205, 616, 410, 54, 0xAD2851)
    stroke([CGPoint(x: -263,y: 146),CGPoint(x: -90,y: 2)],0xD75372,21)
    stroke([CGPoint(x: 263,y: 146),CGPoint(x: 90,y: 2)],0xD75372,21)
    stroke([CGPoint(x: -255,y: -149),CGPoint(x: 0,y: 37),CGPoint(x: 255,y: -149)],0xFFB6C3,26)
    let heart = CGMutablePath()
    heart.move(to: CGPoint(x:0,y:100))
    heart.addCurve(to: CGPoint(x:0,y:-22),control1: CGPoint(x:-160,y:6),control2: CGPoint(x:-53,y:-91))
    heart.addCurve(to: CGPoint(x:0,y:100),control1: CGPoint(x:53,y:-91),control2: CGPoint(x:160,y:6))
    fill(heart,0xFFF8F3)

    let url = URL(fileURLWithPath: file)
    let data = NSMutableData()
    let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, canvas.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(writer))

    // Keep only rendering chunks. ImageIO may append EXIF even to a fresh drawing.
    let bytes = data as Data
    var png = bytes.prefix(8)
    var offset = 8
    while offset < bytes.count {
        let size = bytes[offset..<(offset + 4)].reduce(0) { $0 * 256 + Int($1) }
        let type = String(decoding: bytes[(offset + 4)..<(offset + 8)], as: UTF8.self)
        let next = offset + size + 12
        if ["IHDR", "iCCP", "sRGB", "gAMA", "cHRM", "PLTE", "tRNS", "IDAT", "IEND"].contains(type) {
            png.append(bytes[offset..<next])
        }
        offset = next
    }
    try! png.write(to: url, options: .atomic)
}

draw(1024, to: "apple/iOS/Icons.xcassets/AppIcon.appiconset/Twogether-1024.png", icon: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        draw(size * scale, to: "apple/Mac/Icons.xcassets/AppIcon.appiconset/Twogether-\(size)@\(scale)x.png",
             icon: true, mac: true)
    }
}
draw(512, to: "apple/Shared/Colors.xcassets/Notes.imageset/Notes.png", icon: false)
draw(512, to: "shared/notes.png", icon: false)
draw(512, to: "android/app/src/main/res/drawable-nodpi/notes.png", icon: false)
draw(256, to: "shared/icon.png", icon: true)

let icon = try Data(contentsOf: URL(fileURLWithPath: "shared/icon.png"))
var directory = Data([0,0, 1,0, 1,0, 0,0,0,0, 1,0, 32,0])
for var value in [UInt32(icon.count).littleEndian, UInt32(22).littleEndian] {
    withUnsafeBytes(of: &value) { directory.append(contentsOf: $0) }
}
directory.append(icon)
try directory.write(to: URL(fileURLWithPath: "windows/Twogether/Twogether.ico"), options: .atomic)

import AVFoundation
// Original artwork and a deterministic offline sample for the onboarding prototype.
// Build: xcrun --sdk macosx swiftc mac/Onboarding/Artwork/MakeClip.swift -o .private/clip-test/make-clip
// Run:   .private/clip-test/make-clip .private/clip-test
import AppKit
import CoreText

let width = 960
let height = 640
let fps = 30
let frameCount = 120
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: space,
        components: [
            CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, alpha,
        ])!
}
func rect(_ c: CGContext, _ r: CGRect, _ hex: UInt32, radius: CGFloat = 0) {
    c.setFillColor(color(hex))
    c.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil))
    c.fillPath()
}
func ellipse(_ c: CGContext, _ r: CGRect, _ hex: UInt32, alpha: CGFloat = 1) {
    c.setFillColor(color(hex, alpha))
    c.fillEllipse(in: r)
}
func line(_ c: CGContext, _ points: [CGPoint], _ hex: UInt32, _ w: CGFloat = 1, alpha: CGFloat = 1) {
    guard let first = points.first else { return }
    c.beginPath()
    c.move(to: first)
    for p in points.dropFirst() { c.addLine(to: p) }
    c.setStrokeColor(color(hex, alpha))
    c.setLineWidth(w)
    c.strokePath()
}
func polygon(_ c: CGContext, _ pts: [CGPoint], _ hex: UInt32) {
    c.beginPath()
    c.addLines(between: pts)
    c.closePath()
    c.setFillColor(color(hex))
    c.fillPath()
}
func label(
    _ c: CGContext, _ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ hex: UInt32,
    font: String = "HelveticaNeue-Medium", tracking: CGFloat = 0
) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont(name: font, size: size)!, .foregroundColor: NSColor(cgColor: color(hex))!, .kern: tracking,
    ]
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attrs))
    c.saveGState()
    c.translateBy(x: x, y: y + size)
    c.scaleBy(x: 1, y: -1)
    c.textPosition = .zero
    CTLineDraw(l, c)
    c.restoreGState()
}
func gradient(_ c: CGContext, _ r: CGRect, _ first: UInt32, _ last: UInt32) {
    c.saveGState()
    c.clip(to: r)
    c.drawLinearGradient(
        CGGradient(colorsSpace: space, colors: [color(first), color(last)] as CFArray, locations: [0, 1])!,
        start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), options: [])
    c.restoreGState()
}
struct Random {
    var state: UInt64
    mutating func next() -> CGFloat {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(state >> 32) / CGFloat(UInt32.max)
    }
}
func paper(_ c: CGContext, _ bounds: CGRect, seed: UInt64, count: Int) {
    var rng = Random(state: seed)
    for _ in 0..<count {
        let x = bounds.minX + rng.next() * bounds.width
        let y = bounds.minY + rng.next() * bounds.height
        let a = 0.02 + rng.next() * 0.06
        c.setFillColor(color(0x5C4E37, a))
        c.fill(CGRect(x: x, y: y, width: 0.3 + rng.next() * 0.7, height: 0.3 + rng.next() * 1.1))
    }
}
// Even-odd holes create actual transparent perforations rather than a dotted border.
func stampShape() -> CGPath {
    let p = CGMutablePath()
    p.addRoundedRect(in: CGRect(x: 0, y: 0, width: 174, height: 238), cornerWidth: 2, cornerHeight: 2)
    for i in 0..<14 {
        let x = 5.7 + CGFloat(i) * 12.5
        p.addEllipse(in: CGRect(x: x - 3.2, y: -3.2, width: 6.4, height: 6.4))
        p.addEllipse(in: CGRect(x: x - 3.2, y: 234.8, width: 6.4, height: 6.4))
    }
    for i in 0..<19 {
        let y = 6.5 + CGFloat(i) * 12.5
        p.addEllipse(in: CGRect(x: -3.2, y: y - 3.2, width: 6.4, height: 6.4))
        p.addEllipse(in: CGRect(x: 170.8, y: y - 3.2, width: 6.4, height: 6.4))
    }
    return p
}
func stamp(_ kind: Int) -> CGImage {
    let scale: CGFloat = 3
    let c = CGContext(
        data: nil, width: 522, height: 714, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: scale, y: scale)
    c.translateBy(x: 0, y: 238)
    c.scaleBy(x: 1, y: -1)
    c.addPath(stampShape())
    c.clip(using: .evenOdd)
    let bases: [UInt32] = [0xF5E9CE, 0xF5D5B6, 0xDDE2C5]
    rect(c, CGRect(x: 0, y: 0, width: 174, height: 238), bases[kind])
    let ink: UInt32 = [0x2B4B58, 0x7C4236, 0x304D47][kind]
    c.setStrokeColor(color(ink, 0.6))
    c.setLineWidth(0.65)
    c.stroke(CGRect(x: 10, y: 10, width: 154, height: 218))
    label(c, ["ALPINE AIR", "CÔTE DU SOLEIL", "WILD & FREE"][kind], 18, 19, 9.5, ink, tracking: 1.35)
    let art = CGRect(x: 17, y: 42, width: 140, height: 146)
    c.saveGState()
    c.clip(to: art)
    switch kind {
    case 0:
        gradient(c, art, 0x88B7B7, 0xD3D7BA)
        ellipse(c, CGRect(x: 106, y: 54, width: 30, height: 30), 0xEBCD8D)
        for i in 0..<7 {
            let y = CGFloat(58 + i * 6)
            line(c, [CGPoint(x: 23, y: y), CGPoint(x: CGFloat(60 + i * 5), y: y)], 0xE3E4CA, 0.6, alpha: 0.55)
        }
        polygon(c, [CGPoint(x: 8, y: 161), CGPoint(x: 66, y: 71), CGPoint(x: 115, y: 162)], 0x587C7B)
        polygon(
            c,
            [
                CGPoint(x: 46, y: 102), CGPoint(x: 66, y: 71), CGPoint(x: 85, y: 104), CGPoint(x: 68, y: 94),
                CGPoint(x: 59, y: 108),
            ], 0xF3EACC)
        polygon(c, [CGPoint(x: 47, y: 177), CGPoint(x: 108, y: 93), CGPoint(x: 165, y: 181)], 0x375B64)
        polygon(
            c,
            [
                CGPoint(x: 87, y: 123), CGPoint(x: 108, y: 93), CGPoint(x: 129, y: 126), CGPoint(x: 109, y: 115),
                CGPoint(x: 105, y: 129), CGPoint(x: 99, y: 118),
            ], 0xF8EBD1)
        polygon(
            c,
            [
                CGPoint(x: 10, y: 159), CGPoint(x: 59, y: 143), CGPoint(x: 109, y: 161), CGPoint(x: 160, y: 151),
                CGPoint(x: 160, y: 195), CGPoint(x: 10, y: 195),
            ], 0x75948A)
        for i in 0..<12 {
            let y = CGFloat(165 + i * 2)
            line(c, [CGPoint(x: 24, y: y), CGPoint(x: CGFloat(141 - i * 3), y: y)], 0xDBD9B6, 0.65, alpha: 0.65)
        }
        for x in stride(from: 19, through: 155, by: 13) {
            let h = CGFloat(13 + (x % 18))
            let xx = CGFloat(x)
            polygon(
                c, [CGPoint(x: xx - 5, y: 189), CGPoint(x: xx, y: 189 - h), CGPoint(x: xx + 5, y: 189)], 0x2C514F)
        }
    case 1:
        gradient(c, art, 0xE7A47D, 0xF2CB97)
        ellipse(c, CGRect(x: 53, y: 58, width: 63, height: 63), 0xF8DF99)
        for i in 0..<12 {
            let a = Double(i) * Double.pi / 6
            let cx: CGFloat = 84.5
            let cy: CGFloat = 89.5
            line(
                c,
                [
                    CGPoint(x: cx + CGFloat(cos(a)) * 37, y: cy + CGFloat(sin(a)) * 37),
                    CGPoint(x: cx + CGFloat(cos(a)) * 43, y: cy + CGFloat(sin(a)) * 43),
                ], 0xB97153, 0.65, alpha: 0.65)
        }
        rect(c, CGRect(x: 17, y: 127, width: 140, height: 61), 0x628F94)
        for i in 0..<14 {
            let y = CGFloat(131 + i * 4)
            line(c, [CGPoint(x: 20, y: y), CGPoint(x: 154, y: y)], 0xD2D1A8, 0.7, alpha: 0.6)
        }
        polygon(
            c,
            [
                CGPoint(x: 17, y: 145), CGPoint(x: 42, y: 113), CGPoint(x: 52, y: 116), CGPoint(x: 67, y: 169),
                CGPoint(x: 102, y: 188), CGPoint(x: 17, y: 188),
            ], 0xA65945)
        polygon(
            c,
            [
                CGPoint(x: 17, y: 146), CGPoint(x: 42, y: 113), CGPoint(x: 47, y: 139), CGPoint(x: 33, y: 162),
                CGPoint(x: 41, y: 188), CGPoint(x: 17, y: 188),
            ], 0xCC805B)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 147, y: 178))
        p.addCurve(
            to: CGPoint(x: 77, y: 179), control1: CGPoint(x: 120, y: 165), control2: CGPoint(x: 112, y: 182))
        c.addPath(p)
        c.setStrokeColor(color(0xEED8B0))
        c.setLineWidth(2)
        c.strokePath()
    default:
        gradient(c, art, 0xBBCABB, 0xE2DFB9)
        ellipse(c, CGRect(x: 89, y: 51, width: 48, height: 48), 0xEDE6C3)
        for i in 0..<8 {
            let y = CGFloat(69 + i * 11)
            line(c, [CGPoint(x: 17, y: y), CGPoint(x: 157, y: y)], 0x54776A, 0.4, alpha: 0.2)
        }
        // A hand-drawn swallow, with contrasting wing feathers and forked tail.
        polygon(
            c,
            [
                CGPoint(x: 31, y: 88), CGPoint(x: 65, y: 107), CGPoint(x: 89, y: 116), CGPoint(x: 119, y: 103),
                CGPoint(x: 150, y: 77), CGPoint(x: 128, y: 125), CGPoint(x: 99, y: 139), CGPoint(x: 93, y: 149),
                CGPoint(x: 65, y: 167), CGPoint(x: 74, y: 144), CGPoint(x: 49, y: 151), CGPoint(x: 72, y: 131),
                CGPoint(x: 49, y: 122),
            ], 0x304D47)
        polygon(
            c,
            [
                CGPoint(x: 73, y: 126), CGPoint(x: 92, y: 119), CGPoint(x: 108, y: 119), CGPoint(x: 95, y: 133),
                CGPoint(x: 81, y: 139),
            ], 0xF2E6C7)
        ellipse(c, CGRect(x: 96, y: 116, width: 16, height: 15), 0x384F49)
        polygon(c, [CGPoint(x: 110, y: 119), CGPoint(x: 121, y: 121), CGPoint(x: 110, y: 124)], 0xAF704D)
        ellipse(c, CGRect(x: 106, y: 119, width: 2, height: 2), 0xF5E8CB)
        for i in 0..<5 {
            let z = CGFloat(i)
            line(
                c, [CGPoint(x: 52 + z * 4, y: 108 + z * 3), CGPoint(x: 37 + z * 5, y: 96 + z * 5)], 0xA4B5A0, 0.8,
                alpha: 0.7)
        }
        let stem = CGMutablePath()
        stem.move(to: CGPoint(x: 120, y: 192))
        stem.addCurve(
            to: CGPoint(x: 139, y: 152), control1: CGPoint(x: 137, y: 180), control2: CGPoint(x: 130, y: 167))
        c.addPath(stem)
        c.setStrokeColor(color(0x66765C))
        c.setLineWidth(1)
        c.strokePath()
        for i in 0..<5 {
            let y = CGFloat(157 + i * 6)
            let x = CGFloat(136 - i * 2)
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.rotate(by: -0.5)
            ellipse(c, CGRect(x: -5, y: -2, width: 11, height: 4), 0x72816A)
            c.restoreGState()
        }
    }
    paper(c, art, seed: UInt64(102 + kind), count: 2100)
    c.restoreGState()
    label(
        c, ["LES HAUTES TERRES", "CARNET DE VOYAGE", "HIRUNDO RUSTICA"][kind], 18, 196, 7.3, ink, tracking: 0.9)
    label(c, ["25", "40", "15"][kind], 18, 208, 17, ink, font: "Georgia")
    label(c, "POSTES", 113, 215, 7, ink, tracking: 0.9)
    paper(c, CGRect(x: 0, y: 0, width: 174, height: 238), seed: UInt64(45 + kind), count: 2600)
    return c.makeImage()!
}
let stamps = (0..<3).map(stamp)
func ease(_ t: Double) -> Double {
    let a = max(0, min(1, t))
    return a * a * a * (a * (a * 6 - 15) + 10)
}
func spread(_ t: Double, _ index: Int) -> Double {
    let d = Double(index) * 0.11
    return ease((t - 0.18 - d) / 1.20) * (1 - ease((t - 2.60 - d) / 0.94))
}
func render(_ time: Double, _ c: CGContext) {
    c.saveGState()
    c.translateBy(x: 0, y: CGFloat(height))
    c.scaleBy(x: 1, y: -1)
    gradient(c, CGRect(x: 0, y: 0, width: width, height: height), 0xDCE9EB, 0xC8DCE2)
    // Broad ambient vignette, with a soft grounded shadow under the sleeve.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -17), blur: 38, color: color(0x3F6470, 0.14))
    ellipse(c, CGRect(x: 294, y: 491, width: 397, height: 30), 0xAEC7CE, alpha: 0.35)
    c.restoreGState()
    c.saveGState()
    c.translateBy(x: 480, y: 433)
    c.rotate(by: -0.055)
    let sleeve = CGRect(x: -210, y: -92, width: 420, height: 219)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 23, color: color(0x385361, 0.22))
    rect(c, sleeve, 0xC69B36, radius: 14)
    c.restoreGState()
    gradient(c, CGRect(x: -201, y: -84, width: 402, height: 190), 0xECD16E, 0xD7AC43)
    c.setStrokeColor(color(0xB98B2B, 0.45))
    c.setLineWidth(1)
    c.stroke(CGRect(x: -194, y: -77, width: 388, height: 190))
    c.restoreGState()
    // Stamp pivots follow a fan: lift, arc sideways, settle, then return to the same pose.
    for i in [0, 2, 1] {
        let s = spread(time, i)
        let f = CGFloat(s)
        let positions: [CGFloat] = [-128, 0, 131]
        let angles: [CGFloat] = [-0.30, -0.025, 0.30]
        let settle =
            CGFloat(sin((time - 0.9 - Double(i) * 0.11) * 9) * exp(-max(0, time - 0.9 - Double(i) * 0.11) * 4))
            * f * 0.007
        let x: CGFloat = 480 + positions[i] * f
        let y: CGFloat = 520 - 120 * f - CGFloat(i == 1 ? 14 : 0) * f
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: angles[i] * f + settle)
        c.setShadow(offset: CGSize(width: 2, height: -7), blur: 12, color: color(0x2D4852, 0.21))
        c.translateBy(x: -87, y: -210)
        // CGImage's native origin is bottom-left; compensate inside the artwork transform.
        c.translateBy(x: 0, y: 238)
        c.scaleBy(x: 1, y: -1)
        c.draw(stamps[i], in: CGRect(x: 0, y: 0, width: 174, height: 238))
        c.restoreGState()
    }
    c.saveGState()
    c.translateBy(x: 480, y: 433)
    c.rotate(by: -0.055)
    let front = CGMutablePath()
    front.move(to: CGPoint(x: -210, y: -28))
    front.addCurve(
        to: CGPoint(x: -45, y: -16), control1: CGPoint(x: -163, y: -20), control2: CGPoint(x: -98, y: -16))
    front.addCurve(to: CGPoint(x: 43, y: -16), control1: CGPoint(x: -20, y: 12), control2: CGPoint(x: 20, y: 12))
    front.addCurve(
        to: CGPoint(x: 210, y: -28), control1: CGPoint(x: 108, y: -16), control2: CGPoint(x: 161, y: -22))
    front.addLine(to: CGPoint(x: 210, y: 112))
    front.addQuadCurve(to: CGPoint(x: 195, y: 127), control: CGPoint(x: 210, y: 127))
    front.addLine(to: CGPoint(x: -195, y: 127))
    front.addQuadCurve(to: CGPoint(x: -210, y: 112), control: CGPoint(x: -210, y: 127))
    front.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: color(0x806223, 0.14))
    c.addPath(front)
    c.setFillColor(color(0xEBC752))
    c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(front)
    c.clip()
    gradient(c, CGRect(x: -210, y: -30, width: 420, height: 160), 0xF3D771, 0xDBB240)
    paper(c, CGRect(x: -210, y: -30, width: 420, height: 160), seed: 999, count: 6500)
    line(
        c,
        [CGPoint(x: -198, y: -12), CGPoint(x: -198, y: 109), CGPoint(x: 198, y: 109), CGPoint(x: 198, y: -12)],
        0x9E7C30, 0.75, alpha: 0.27)
    line(c, [CGPoint(x: -195, y: 112), CGPoint(x: 195, y: 112)], 0xFFF0B1, 0.8, alpha: 0.6)
    // Blind-embossed collector's detail rather than a product logo.
    label(c, "FIELD NOTES", -65, 45, 11, 0xAD8935, tracking: 3)
    line(c, [CGPoint(x: -27, y: 68), CGPoint(x: 27, y: 68)], 0xAF8A31, 0.6, alpha: 0.7)
    label(c, "No. 036", -24, 78, 8, 0xAF8A31, font: "Georgia", tracking: 1)
    c.restoreGState()
    c.restoreGState()
    c.restoreGState()
}
func bitmap() -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
}
func savePNG(_ url: URL, time: Double) throws {
    let c = bitmap()
    render(time, c)
    let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: url)
}
func run() throws {
    guard CommandLine.arguments.count == 2 else {
        throw NSError(
            domain: "MakeClip", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Usage: make-clip <output-directory>"])
    }
    let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let movie = dir.appendingPathComponent("stamps.mp4")
    if FileManager.default.fileExists(atPath: movie.path) { try FileManager.default.removeItem(at: movie) }
    let writer = try AVAssetWriter(outputURL: movie, fileType: .mp4)
    let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 5_000_000, AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
    guard writer.canAdd(input) else {
        throw NSError(
            domain: "MakeClip", code: 2, userInfo: [NSLocalizedDescriptionKey: "H.264 output unavailable"])
    }
    writer.add(input)
    guard writer.startWriting() else { throw writer.error! }
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<frameCount {
        try autoreleasepool {
            while !input.isReadyForMoreMediaData {
                if writer.status == .failed { throw writer.error! }
                Thread.sleep(forTimeInterval: 0.002)
            }
            var buffer: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBuffer(
                kCFAllocatorDefault, adaptor.pixelBufferPool!, &buffer)
            guard status == kCVReturnSuccess, let b = buffer else {
                throw NSError(domain: "MakeClip", code: Int(status))
            }
            CVPixelBufferLockBaseAddress(b, [])
            defer { CVPixelBufferUnlockBaseAddress(b, []) }
            let c = CGContext(
                data: CVPixelBufferGetBaseAddress(b), width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            render(Double(frame) / Double(fps), c)
            guard adaptor.append(b, withPresentationTime: CMTime(value: Int64(frame), timescale: Int32(fps)))
            else { throw writer.error ?? NSError(domain: "MakeClip", code: 3) }
        }
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: Int64(frameCount), timescale: Int32(fps)))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { throw writer.error ?? NSError(domain: "MakeClip", code: 4) }
    try savePNG(dir.appendingPathComponent("stamps.png"), time: 2.1)
    print("Created stamps.mp4 + stamps.png · 960×640 · H.264 · 120 frames · 30 fps · 4.00 s · silent")
}
do { try run() } catch {
    fputs("MakeClip: \(error.localizedDescription)\n", stderr)
    exit(1)
}

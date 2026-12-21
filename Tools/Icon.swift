import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// The app mark is three concentric C-shaped traces, each ending in two pads.
func color(_ c: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(c >> 16) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: alpha)
}
func icon(_ n: Int, to url: URL, flat: Bool = false) {
    let s = CGFloat(n) / 1024
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: (flat ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast).rawValue)!
    c.scaleBy(x: s, y: s)
    func gradient(_ a: CGPoint, _ b: CGPoint, _ colors: [Int]) {
        let g = CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: nil)!
        c.drawLinearGradient(g, start: a, end: b, options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
    }
    if flat {
        gradient(CGPoint(x: 220, y: 1024), CGPoint(x: 805, y: 0), [0x204451, 0x102831, 0x0C1824, 0x07121D])
        c.translateBy(x: 512, y: 512)
        c.scaleBy(x: 1.19, y: 1.19)
        c.translateBy(x: -512, y: -512)
    } else {
        let plate = CGPath(
            roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 191, cornerHeight: 191,
            transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -15 * s), blur: 23 * s, color: color(0, 0.36))
        c.addPath(plate)
        c.setFillColor(color(0x121B2D))
        c.fillPath()
        c.restoreGState()
        c.addPath(plate)
        c.clip()
        gradient(CGPoint(x: 275, y: 924), CGPoint(x: 749, y: 100), [0x204451, 0x102831, 0x0C1824, 0x07121D])
        c.addPath(plate)
        c.setStrokeColor(color(0xBDECE6, 0.35))
        c.setLineWidth(13)
        c.strokePath()
    }
    c.setLineCap(.round)
    c.setLineJoin(.round)
    for i in (n > 32 ? [0, 1, 2] : [0, 1]) {
        let r: CGFloat = (n > 32 ? 286 - 92 * CGFloat(i) : 265 - 135 * CGFloat(i))
        let t: CGFloat = n > 32 ? 36 : 55
        let angle: CGFloat = .pi * (i == 2 ? 0.23 : (i == 1 ? 0.195 : 0.175))
        let center = CGPoint(x: 527, y: 512)
        let path = CGMutablePath()
        path.addArc(center: center, radius: r, startAngle: angle, endAngle: 2 * .pi - angle, clockwise: false)
        let stops = [
            CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle)),
            CGPoint(x: center.x + r * cos(angle), y: center.y - r * sin(angle)),
        ]
        let pads = CGMutablePath()
        let endPads = stops
        for q in endPads {
            pads.addEllipse(in: CGRect(x: q.x - t, y: q.y - t, width: t * 2, height: t * 2))
        }
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 13 * s, color: color(0, 0.72))
        c.setLineWidth(t + 3)
        c.setStrokeColor(color(0x062824))
        c.addPath(path)
        c.strokePath()
        c.setFillColor(color(0x183E45))
        c.addPath(pads)
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(path.copy(strokingWithWidth: t, lineCap: .round, lineJoin: .round, miterLimit: 10))
        c.clip()
        let colors = [[0xC8FFF1, 0x4EF4CF, 0x19CAC4], [0x85F7E4, 0x30D9C5, 0x25A5D2], [0x79C3FF, 0x7D8CFA]]
        gradient(CGPoint(x: 330, y: 820), CGPoint(x: 625, y: 185), colors[i])
        c.restoreGState()
        c.saveGState()
        c.addPath(pads)
        c.clip()
        gradient(CGPoint(x: 330, y: 820), CGPoint(x: 625, y: 185), colors[i])
        c.restoreGState()
        for p in endPads {
            c.setFillColor(color(0x102231))
            let radius = t * 0.44
            c.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        }
    }
    let dst = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, c.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dst))
}
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for n in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let ext = factor == 1 ? "" : "@2x"
        icon(n * factor, to: dir.appendingPathComponent("icon_\(n)x\(n)\(ext).png"))
    }
}

// Store the standard PNG representations in an ICNS container.
func block(_ type: String, _ bytes: Data) -> Data {
    var size = UInt32(bytes.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: &size) { Data($0) } + bytes
}
var payload = Data()
for (key, name) in [
    ("icp4", "16x16"), ("ic11", "16x16@2x"), ("icp5", "32x32"), ("ic12", "32x32@2x"),
    ("ic07", "128x128"), ("ic13", "128x128@2x"), ("ic08", "256x256"), ("ic14", "256x256@2x"),
    ("ic09", "512x512"), ("ic10", "512x512@2x"),
] {
    let path = dir.appendingPathComponent("icon_\(name).png")
    payload += block(key, try Data(contentsOf: path))
}
try block("icns", payload).write(to: dir.deletingLastPathComponent().appendingPathComponent("Circuits.icns"))

if CommandLine.arguments.count > 2 { icon(1024, to: URL(fileURLWithPath: CommandLine.arguments[2]), flat: true) }

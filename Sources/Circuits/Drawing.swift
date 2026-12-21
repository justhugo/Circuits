import CoreText

#if os(macOS)
    import AppKit
#else
    import UIKit
    typealias NSFont = UIFont
#endif

func ink(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
        blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}
func layerInk(_ name: String) -> Int {
    switch name {
    case "F.Cu": return 0x47E7CA
    case "B.Cu": return 0x8E9CFF
    default:
        let palette = [0x5FBBFA, 0xEE91C8, 0xFBAB75, 0xD3DC65, 0xAF8AF5]
        let n = Int(name.filter(\.isNumber)) ?? 1
        return palette[max(0, n - 1) % palette.count]
    }
}
func layerTitle(_ id: String) -> String {
    if id == "F.Cu" { return "Front" }
    if id == "B.Cu" { return "Back" }
    return "Inner " + id.filter(\.isNumber)
}

extension CGContext {
    func path(_ points: [CGPoint], close: Bool = false) {
        guard !points.isEmpty else { return }
        addLines(between: points)
        if close { closePath() }
    }
    func fillPoly(_ pts: [CGPoint], _ color: CGColor) {
        setFillColor(color)
        path(pts, close: true)
        fillPath(using: .evenOdd)
    }
    func stroke(_ pts: [CGPoint], _ color: CGColor, _ width: CGFloat, close: Bool = false) {
        setStrokeColor(color)
        setLineWidth(width)
        path(pts, close: close)
        strokePath()
    }
    func dot(_ p: CGPoint, _ r: CGFloat, _ color: CGColor) {
        setFillColor(color)
        fillEllipse(in: p.box(r * 2, r * 2))
    }
    func rounded(_ rect: CGRect, _ radius: CGFloat, _ fill: CGColor, stroke: CGColor? = nil, lineWidth: CGFloat = 1) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        setFillColor(fill)
        addPath(path)
        fillPath()
        if let stroke {
            setStrokeColor(stroke)
            setLineWidth(lineWidth)
            addPath(path)
            strokePath()
        }
    }
    func gradient(_ a: CGPoint, _ b: CGPoint, _ colors: [CGColor]) {
        if let grad = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)
        {
            drawLinearGradient(grad, start: a, end: b, options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        }
    }
    func label(
        _ text: String, _ p: CGPoint, _ size: CGFloat, _ color: CGColor,
        _ weight: NSFont.Weight = .regular, anchor: CGFloat = 0.5, vertical: CGFloat = 0.5, angle: CGFloat = 0,
        mono: Bool = false, maxWidth: CGFloat = .infinity, badge: CGColor? = nil, serif: Bool = false
    ) {
        guard size.isFinite, size > 0, !text.isEmpty else { return }
        saveGState()
        translateBy(x: p.x, y: p.y)
        rotate(by: angle)
        // Keep type at a comfortable native font size and scale in the CTM.
        // This also keeps small PCB text sharp in vector exports.
        let base: CGFloat = 24
        let scale = size / base
        scaleBy(x: scale, y: scale)
        var font =
            mono
            ? NSFont.monospacedSystemFont(ofSize: base, weight: weight)
            : NSFont.systemFont(ofSize: base, weight: weight)
        if serif, let descriptor = font.fontDescriptor.withDesign(.serif) {
            #if os(macOS)
                font = NSFont(descriptor: descriptor, size: base) ?? font
            #else
                font = UIFont(descriptor: descriptor, size: base)
            #endif
        }
        let displayText = text.displayName
        let lines = displayText.components(separatedBy: "\n")
        #if os(macOS)
            let textColor = NSColor(cgColor: color) ?? .white
        #else
            let textColor = UIColor(cgColor: color)
        #endif
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        let total = CGFloat(lines.count) * base * 1.18
        for (index, word) in lines.enumerated() {
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: attrs))
            let w = CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))
            let sx = min(1, maxWidth / scale / max(w, 0.01))
            let x = -anchor * w * sx
            let y = (0.5 - vertical) * total + (CGFloat(index) - CGFloat(lines.count - 1) / 2) * base * 1.18
            if let badge {
                rounded(CGRect(x: x - 8, y: y - 16, width: w * sx + 16, height: 32), 6, badge)
            }
            saveGState()
            translateBy(x: x, y: y + font.capHeight * 0.5)
            scaleBy(x: sx, y: -1)
            textMatrix = .identity
            textPosition = .zero
            CTLineDraw(l, self)
            restoreGState()
        }
        restoreGState()
    }
}

struct ViewOptions: Equatable {
    var thicknessOverride: CGFloat?
    var hidden = Set<String>()
    var bodies = false
    var labels = true
    var fills = true
    var silk = true
    var holes = true
    var contrast = false
    var grid = true
    var mapSheet = true
    var sheetsParts = Set<String>()
    var selection: Selection?
    var hover: Selection?
    var net: String? {
        if case .net(let s) = selection { return s }
        return nil
    }
    var part: String? {
        if case .part(let s) = selection { return s }
        return nil
    }
}
struct Hit {
    var target: Selection?
    var text: String
    var link: String?
    var alternate: Selection?
    init(_ target: Selection?, _ text: String, link: String? = nil, alternate: Selection? = nil) {
        self.target = target
        self.text = text
        self.link = link
        self.alternate = alternate
    }
}

func drawBackground(_ ctx: CGContext, _ frame: CGRect, grid: Bool) {
    ctx.saveGState()
    ctx.setFillColor(ink(0x101319))
    ctx.fill(frame)
    let colors = [ink(0x1D2631), ink(0x11151D), ink(0x0F1218)]
    if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)
    {
        ctx.drawRadialGradient(
            g, startCenter: frame.center, startRadius: 0, endCenter: frame.center,
            endRadius: max(frame.width, frame.height) * 0.67, options: [.drawsAfterEndLocation])
    }
    if grid {
        ctx.setFillColor(ink(0xACC4D9, 0.16))
        for x in stride(from: frame.minX + 10, through: frame.maxX, by: 22) {
            for y in stride(from: frame.minY + 10, through: frame.maxY, by: 22) {
                ctx.fillEllipse(in: CGPoint(x, y).box(1.25, 1.25))
            }
        }
    }
    ctx.restoreGState()
}

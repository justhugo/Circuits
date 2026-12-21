import ImageIO
import UniformTypeIdentifiers

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

enum Artwork {
    static func bitmap(_ size: CGSize, scale: CGFloat = 1, paint: (CGContext) -> Void) throws -> Data {
        let w = Int(size.width * scale)
        let h = Int(size.height * scale)
        guard w > 0, h > 0, w * h <= 90_000_000,
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            throw ReadError("The view is too large to export.")
        }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        paint(ctx)
        let data = NSMutableData()
        guard let cg = ctx.makeImage(),
            let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else {
            throw ReadError("Could not create the image.")
        }
        CGImageDestinationAddImage(dest, cg, nil)
        guard CGImageDestinationFinalize(dest) else { throw ReadError("Could not encode the image.") }
        return data as Data
    }
    static func pdf(_ size: CGSize, paint: (CGContext) -> Void) throws -> Data {
        let data = NSMutableData()
        var frame = CGRect(origin: .zero, size: size)
        guard let sink = CGDataConsumer(data: data), let ctx = CGContext(consumer: sink, mediaBox: &frame, nil) else {
            throw ReadError("Could not create PDF.")
        }
        ctx.beginPDFPage(nil)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        paint(ctx)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }
}
struct ArtworkView {
    var board: Board?
    var sheet: Sheet?
    var pose: Pose
    var options: ViewOptions
    var frame: CGRect
    var projection: Projection {
        let margin = min(frame.height * 0.16, 42 + min(1, pose.gap * 1.6) * 26)
        let box = board.map { options.bodies ? $0.assemblyBounds : $0.bounds }
        return Projection(
            box ?? sheet?.bounds ?? .zero, in: frame.insetBy(dx: board == nil ? 10 : 18, dy: margin), pose,
            layers: board?.layers ?? [], fractions: board?.layerDepths ?? [],
            extent: board?.depth(override: options.thicknessOverride, extra: pose.gap),
            front: options.bodies ? board?.frontHeight ?? 0 : 0,
            back: options.bodies ? board?.backHeight ?? 0 : 0)
    }
    func hit(_ q: CGPoint) -> Hit? {
        if let board { return BoardDrawing(board: board, camera: projection, options: options).hit(q) }
        if let sheet { return PaperDrawing(sheet: sheet, camera: projection, options: options).hit(q) }
        return nil
    }
    func draw(_ c: CGContext) {
        c.saveGState()
        c.clip(to: frame)
        if let board {
            drawBackground(c, frame, grid: options.grid)
            BoardDrawing(board: board, camera: projection, options: options).render(c)
        } else if let sheet {
            c.setFillColor(ink(0xFBFAF6))
            c.fill(frame)
            PaperDrawing(sheet: sheet, camera: projection, options: options).render(c)
        }
        c.restoreGState()
    }
}

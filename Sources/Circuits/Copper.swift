#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

struct BoardDrawing {
    let board: Board
    let camera: Projection
    let options: ViewOptions
    var visible: [String] { camera.frontFirst.filter { !options.hidden.contains($0) } }
    var px: CGFloat { 1 / camera.scale }
    var exploded: Bool { camera.span > 0 && camera.pose.gap > 0.0001 }
    var focused: Bool { options.selection != nil || !options.sheetsParts.isEmpty }
    var highlight: CGColor { ink(0xFFE286) }
    func selected(_ name: String) -> Bool { options.part == name || options.sheetsParts.contains(name) }
    func hit(_ q: CGPoint) -> Hit? {
        for l in visible {
            if options.bodies && (exploded || l == visible.first || camera.pose.angled),
                let part = visibleParts(on: l).last(where: { part in
                    part.hasBody && meshes(part, at: camera.z(l)).contains { $0.contains(q) }
                })
            {
                return Hit(.part(part.ref), "\(part.ref)   \(part.value)")
            }
            guard !camera.edgeOn else { continue }
            let p = q.applying(camera.transform(camera.z(l)).inverted())
            let parts = board.instances[l] ?? []
            if options.labels && !exploded && l == visible.first,
                let label = parts.first(where: { part in
                    let size = min(
                        15,
                        min(
                            part.body.width * camera.scale * 1.32 / CGFloat(max(2, part.ref.count)),
                            part.body.height * camera.scale * 0.57))
                    guard size >= 7.8 else { return false }
                    let center = part.center.applying(camera.transform(camera.z(l)))
                    return center.box(size * (CGFloat(part.ref.count) * 0.62 + 0.7), size * 1.32).contains(q)
                })
            {
                let pad = label.pads.first { $0.net.connected && $0.contains(p, slack: 0) }
                return Hit(.part(label.ref), "\(label.ref)   \(label.value)", alternate: pad.map { .net($0.net) })
            }
            for pad in board.lands[l] ?? [] where pad.contains(p, slack: min(0.08, px * 2)) {
                let label = pad.net.connected ? pad.net : "No net"
                let net: Selection? = pad.net.connected ? .net(pad.net) : nil
                return Hit(.part(pad.ref), "\(pad.ref) · \(pad.number)    \(label)", alternate: net)
            }
            if let v = board.drillings[l]?.first(where: { ($0.p - p).length <= $0.w / 2 + 2 * px && $0.net.connected })
            {
                return Hit(.net(v.net), "\(v.net)   Via · Ø \(v.drill.width.nice) mm")
            }
            var nearest = CGFloat.infinity
            var name = ""
            for t in board.traces[l] ?? [] where t.net.connected {
                for (a, b) in zip(t.points, t.points.dropFirst()) {
                    let d = p.distance(a, b) - t.width / 2
                    if d <= 3 * px && d < nearest {
                        nearest = d
                        name = t.net
                    }
                }
            }
            if !name.isEmpty { return Hit(.net(name), "\(name)   \(l)") }
            if let part = parts.last(where: { $0.contains(p) }) {
                return Hit(.part(part.ref), "\(part.ref)   \(part.value)")
            }
        }
        return nil
    }
    func render(_ c: CGContext) {
        c.saveGState()
        c.setLineCap(.round)
        c.setLineJoin(.round)
        let order = Array(visible.reversed())
        let active = options.net
        let mask = CGMutablePath()
        for edge in board.edges {
            mask.addLines(between: edge)
            mask.closeSubpath()
        }
        let connectors =
            exploded && options.holes ? board.vias + board.pads.filter { $0.drill.width > 0 && $0.net.connected } : []
        let viaOpacity = min(0.24, max(0.07, 0.24 * sqrt(180 / CGFloat(max(1, connectors.count)))))
        var previous: String?
        let scale = camera.scale
        for (index, l) in order.enumerated() {
            let level = camera.z(l)
            let xf = camera.transform(level)
            let foremost = l == visible.first
            let color = layerInk(l)
            let factor: CGFloat = exploded || foremost ? 1 : 0.58
            // A continuous edge at the physical limit gives the closed board
            // its real silhouette, including while looking straight along it.
            if camera.span > 0 && camera.pose.gap < 0.05, let prev = previous {
                let lower = camera.transform(camera.z(prev))
                let alpha = max(0, min(1, 1 - camera.pose.gap / 0.05))
                for edge in board.edges where edge.count > 1 {
                    c.saveGState()
                    c.setAlpha(alpha)
                    for i in edge.indices {
                        let a = edge[i]
                        let b = edge[(i + 1) % edge.count]
                        let d = b - a
                        guard d.length > 0 else { continue }
                        let shade = abs(
                            (Double(d.y) * camera.xAxis.z - Double(d.x) * camera.yAxis.z) / Double(d.length))
                        c.fillPoly(
                            [a.applying(lower), b.applying(lower), b.applying(xf), a.applying(xf)],
                            ink(shade > 0.58 ? 0x215256 : 0x123438))
                    }
                    c.restoreGState()
                }
            }
            if exploded, options.holes, let prev = previous {
                let lower = camera.transform(camera.z(prev))
                for via in connectors
                where via.layers.contains(l) && via.layers.contains(prev) {
                    let a = via.p.applying(lower)
                    let b = via.p.applying(xf)
                    let bright = active == via.net
                    let opacity: CGFloat = bright ? 1 : (focused ? 0.055 : viaOpacity)
                    c.stroke(
                        [a, b], ink(bright ? 0xF6BC4A : 0xA8C9CF, opacity),
                        max(0.7, min(via.w * scale * 0.44, bright ? 5 : 2)))
                    if bright { c.stroke([a, b], ink(0xFFFFCB), 1.25) }
                }
            }
            previous = l
            let layerParts = visibleParts(on: l)
            let facingEye = (l == "B.Cu" ? -1.0 : 1.0) * camera.normal.z >= 0
            let populate = options.bodies && (foremost || exploded || camera.pose.angled)
            if populate && !facingEye { bodies(c, layerParts, level: level) }
            if camera.edgeOn {
                for edge in board.edges { c.stroke(edge.map { $0.applying(xf) }, ink(color), 1.25, close: true) }
                if populate && facingEye { bodies(c, layerParts, level: level) }
                continue
            }
            c.saveGState()
            c.concatenate(xf)
            if index == 0 || exploded {
                c.saveGState()
                if index == 0 {
                    c.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: ink(0, 0.5))
                    c.addPath(mask)
                    c.setFillColor(ink(0x09181D))
                    c.fillPath(using: .evenOdd)
                }
                c.restoreGState()
                c.saveGState()
                c.addPath(mask)
                c.clip(using: .evenOdd)
                let b = board.bounds
                if exploded {
                    c.gradient(
                        CGPoint(b.minX, b.minY), CGPoint(b.maxX, b.maxY), [ink(0x122430, 0.71), ink(0x101721, 0.62)])
                    c.setFillColor(ink(color, 0.08))
                    c.fill(b)
                } else {
                    c.gradient(
                        CGPoint(b.minX, b.minY), CGPoint(b.maxX, b.maxY), [ink(0x103637), ink(0x09252D), ink(0x102431)])
                }
                c.restoreGState()
                c.addPath(mask)
                c.setLineWidth(1.15 * px)
                c.setStrokeColor(ink(exploded ? color : 0x96E1D8, 0.74))
                c.strokePath()
            }
            if options.fills {
                for z in board.zones where z.layer == l {
                    let chosen = active == z.net
                    if z.filled {
                        let opacity: CGFloat = chosen ? 0.55 : (focused ? 0.055 : (foremost || exploded ? 0.27 : 0.066))
                        c.fillPoly(z.points, ink(chosen ? 0xFFD466 : color, opacity))
                    } else {
                        c.saveGState()
                        c.setLineDash(phase: 0, lengths: [4 * px, 3 * px])
                        c.stroke(z.points, ink(color, 0.62), px, close: true)
                        c.restoreGState()
                    }
                }
            }
            for t in board.traces[l] ?? [] {
                let hover = options.hover == .net(t.net)
                let alpha: CGFloat =
                    active == t.net || hover ? 1 : (focused ? 0.18 : (options.contrast ? 1 : factor * 0.84))
                let stroke = active == t.net ? 0xFFE982 : (hover ? 0xFCFFF6 : color)
                c.stroke(t.points, ink(stroke, alpha), max(px * (options.contrast ? 1.6 : 0.7), t.width))
            }
            if let active {
                for t in board.traces[l] ?? [] where t.net == active {
                    c.stroke(t.points, ink(0xFFBB3F, 0.28), t.width + px * (options.contrast ? 7 : 4))
                    c.stroke(t.points, ink(0xFFE789), max(px * (options.contrast ? 2.6 : 1.7), t.width))
                }
            }
            for g in board.graphics where g.layer == l || (options.silk && g.layer == String(l.prefix(2)) + "SilkS") {
                if g.filled {
                    c.fillPoly(g.points, ink(0xDEFCF5, focused ? 0.4 : 0.95))
                } else {
                    c.stroke(
                        g.points, ink(0xD6EAED, focused ? 0.3 : factor * 0.9), max(g.width, px * 0.6), close: g.closed)
                }
            }
            if options.silk && !l.hasPrefix("In") {
                for text in board.legends where text.layer == String(l.prefix(2)) + "SilkS" && text.size * scale >= 5 {
                    c.saveGState()
                    c.translateBy(x: text.p.x, y: text.p.y)
                    c.rotate(by: text.angle)
                    if text.mirror { c.scaleBy(x: -1, y: 1) }
                    c.label(
                        text.text, .zero, text.size * 1.24, ink(0xD3E8E7, focused ? 0.23 : factor * 0.78), .medium,
                        mono: true)
                    c.restoreGState()
                }
            }
            for d in board.drillings[l] ?? [] where exploded || foremost || !d.layers.contains(visible.first ?? "") {
                drawPad(c, d, true, factor)
            }
            for pad in board.lands[l] ?? [] where exploded || foremost || !pad.layers.contains(visible.first ?? "") {
                drawPad(c, pad, false, factor)
            }
            c.restoreGState()
            if populate && facingEye { bodies(c, layerParts, level: level) }
            c.saveGState()
            c.concatenate(xf)
            for part in layerParts {
                let selected = selected(part.ref)
                let hovering = options.hover == .part(part.ref)
                let involved = active.map { part.nets.contains($0) } ?? false
                if selected || hovering || involved {
                    let outline = part.body.padded(max(0.09, 2.2 * px)).corners.map {
                        part.origin + $0.rotated(part.angle)
                    }
                    let color = hovering ? 0xFFFFFF : 0xFFE476
                    if !involved { c.fillPoly(outline, ink(color, 0.14)) }
                    c.stroke(outline, ink(color, involved ? 0.72 : 1), px * (involved ? 1.25 : 2.2), close: true)
                }
            }
            c.restoreGState()
            if options.labels || options.selection != nil || options.hover != nil {
                var labelAreas = [CGRect]()
                for part in layerParts
                where foremost || exploded || selected(part.ref) || options.hover == .part(part.ref) || active != nil {
                    let hover = options.hover == .part(part.ref)
                    let focus = selected(part.ref) || hover
                    let lit = focus || (active.map { part.nets.contains($0) } ?? false)
                    let size = min(
                        15,
                        min(
                            part.body.width * scale * 1.32 / CGFloat(max(2, part.ref.count)),
                            part.body.height * scale * 0.57))
                    let bodyHeight = populate && part.hasBody ? part.extrusion : 0
                    let p = part.center.applying(camera.transform(level + bodyHeight))
                    if lit || (options.labels && !focused && size >= 7.8 && !exploded) {
                        let fontSize: CGFloat = lit ? 12 : size
                        let area = p.box(fontSize * (CGFloat(part.ref.count) * 0.62 + 1), fontSize * 1.55)
                        if !hover && labelAreas.contains(where: { $0.intersects(area) }) { continue }
                        labelAreas.append(area)
                        c.label(
                            part.ref, p, fontSize, ink(lit ? 0x18202C : 0xF0F8F8), .semibold, mono: true,
                            badge: lit ? ink(hover ? 0xFFFFFF : 0xFFE27C) : ink(0x0B1B21, 0.86))
                    }
                }
            }
            if exploded {
                let pts = board.bounds.corners.map { $0.applying(xf) }
                if let p = pts.min(by: { $0.x < $1.x }) {
                    c.label(
                        l, p + CGPoint(-9, 0), 11, ink(color), .semibold, anchor: 1, mono: true,
                        badge: ink(0x111820, 0.96))
                }
            }
        }
        // Redraw the selected path above the transparent stack so a route
        // stays continuous even when concealed by several copper pours.
        if let active, visible.count > 1 {
            for l in order {
                let xf = camera.transform(camera.z(l))
                for t in board.traces[l] ?? [] where t.net == active {
                    let line = t.points.map { $0.applying(xf) }
                    c.stroke(line, ink(0xFFF0A4, 0.86), max(1.25, min(3, scale * t.width * 0.45)))
                }
                for via in board.drillings[l] ?? [] where via.net == active {
                    let ring = (0..<28).map { i in
                        (via.p + CGPoint(via.w / 2, 0).rotated(CGFloat(i) * CGFloat.pi / 14)).applying(xf)
                    }
                    c.stroke(ring, ink(0xFFE288), 1.3, close: true)
                }
            }
        }
        c.restoreGState()
    }
    private func drawPad(_ c: CGContext, _ d: Pad, _ via: Bool, _ strength: CGFloat) {
        let lit = options.net == d.net || options.hover == .net(d.net) || (!via && selected(d.ref))
        let alpha: CGFloat = lit ? 1 : (focused ? 0.27 : strength)
        let color = lit ? 0xFFE88A : (via ? 0xA9C5BD : (strength < 1 ? 0x9EA7E0 : 0xEAB673))
        c.saveGState()
        c.translateBy(x: d.p.x, y: d.p.y)
        c.rotate(by: d.angle)
        let box = CGPoint.zero.box(d.w, d.h)
        let radius = min(d.w, d.h)
        let r: CGFloat =
            ["circle", "oval"].contains(d.shape)
            ? radius * 0.5 : (d.shape == "roundrect" ? min(0.5, max(0, d.rounding)) * radius : 0)
        if lit {
            c.rounded(box.padded(1.8 * px), r + 1.8 * px, ink(0xF9C555, 0.32), stroke: ink(0xFFE791), lineWidth: px)
        }
        c.rounded(
            box, r, ink(color, alpha), stroke: ink(0xFFF2CE, 0.5 * alpha), lineWidth: min(px * 0.8, radius * 0.09))
        if !via && strength == 1 && !focused && radius > 5 * px {
            c.saveGState()
            c.addPath(CGPath(roundedRect: box, cornerWidth: r, cornerHeight: r, transform: nil))
            c.clip()
            c.gradient(
                CGPoint(box.minX, box.minY), CGPoint(box.maxX, box.maxY),
                [ink(0xFFDD99), ink(0xE4B675), ink(0xF5C879)])
            c.restoreGState()
        }
        if d.drill.width > 0 {
            let drill = d.drill
            c.rounded(CGPoint.zero.box(drill.width, drill.height), min(drill.width, drill.height) / 2, ink(0x071015))
        }
        c.restoreGState()
    }

    private func visibleParts(on l: String) -> [Part] {
        let parts = board.instances[l] ?? []
        if !options.bodies { return parts }
        return parts.sorted { camera.depth($0.center, $0.extrusion / 2) < camera.depth($1.center, $1.extrusion / 2) }
    }
    struct Mesh {
        let base, cap: [CGPoint]
        func contains(_ q: CGPoint) -> Bool {
            guard CGRect.enclosing(base + cap).contains(q) else { return false }
            func inside(_ p: [CGPoint]) -> Bool {
                let cg = CGMutablePath()
                cg.addLines(between: p)
                cg.closeSubpath()
                return cg.contains(q)
            }
            if inside(cap) || inside(base) { return true }
            for i in base.indices {
                let j = (i + 1) % base.count
                if inside([base[i], base[j], cap[j], cap[i]]) { return true }
            }
            return false
        }
    }
    func meshes(_ part: Part, at level: CGFloat) -> [Mesh] {
        let a = camera.transform(level)
        let b = camera.transform(level + part.extrusion)
        return part.panels.map { rect in
            let shape = part.contour(rect)
            return Mesh(base: shape.map { $0.applying(a) }, cap: shape.map { $0.applying(b) })
        }
    }
    // Leads can only be estimated where the actual lands extend outside
    // a package wall. Keep QFN thermal pads, BGA balls and through holes clear.
    private func leads(_ c: CGContext, _ part: Part, at level: CGFloat) {
        guard part.pads.count > 2, !part.roundBody, part.panels.count == 1,
            part.body.width * camera.scale > 14
        else { return }
        let base = camera.transform(level)
        let shoulder = camera.transform(level + part.extrusion * 0.42)
        for pad in part.pads where pad.drill.width == 0 {
            let local = (pad.p - part.origin).rotated(-part.angle)
            let wall = CGPoint(
                min(part.body.maxX, max(part.body.minX, local.x)), min(part.body.maxY, max(part.body.minY, local.y)))
            let d = local - wall
            let length = d.length
            guard length > 0.04 && length < min(1.8, max(pad.w, pad.h)),
                abs(d.x * d.y) < 0.0001
            else { continue }
            let knee = wall + d * 0.42
            let a = pad.p.applying(base)
            let b = (part.origin + knee.rotated(part.angle)).applying(base)
            let c1 = (part.origin + (wall + d * 0.18).rotated(part.angle)).applying(shoulder)
            let end = (part.origin + wall.rotated(part.angle)).applying(shoulder)
            let width = max(0.55, min(0.42, min(pad.w, pad.h) * 0.62) * camera.scale)
            c.stroke([a, b, c1, end], ink(0x758993), width)
            c.stroke([a, b], ink(0xD9DFE5), width * 0.85)
            c.stroke([c1, end], ink(0xC5D4DE), width * 0.86)
        }
    }
    private func bodies(_ c: CGContext, _ parts: [Part], level: CGFloat) {
        for part in parts where part.hasBody {
            let lit =
                selected(part.ref) || options.hover == .part(part.ref) || (options.net.map(part.nets.contains) ?? false)
            let passive = part.pads.count == 2
            let ceramic = part.ref.hasPrefix("C")
            let metal = part.ref.hasPrefix("J") || part.ref.hasPrefix("Y")
            let color: [Int] =
                ceramic
                ? [0xE6BD88, 0x97673D]
                : metal
                    ? [0xBBC8CE, 0x63727C] : part.ref.hasPrefix("L") ? [0x6E7276, 0x33383E] : [0x39434F, 0x131821]
            let exterior = part.mountSign * CGFloat(camera.normal.z) >= 0
            c.saveGState()
            if focused && !lit { c.setAlpha(0.29) }
            if exterior { leads(c, part, at: level) }
            for (index, mesh) in meshes(part, at: level).enumerated() {
                let foot = mesh.base
                let top = mesh.cap
                let rim = lit ? ink(0xFFE37A) : ink(0xB6CCD0, 0.5)
                let outline = exterior ? top : foot
                let body = part.panels[index]
                let rect = !part.roundBody && foot.count == 4
                let ends = body.width > body.height ? [1, 3] : [0, 2]
                let points = part.contour(body)
                for i in foot.indices {
                    let j = (i + 1) % foot.count
                    let d = points[j] - points[i]
                    let dot =
                        (Double(d.y) * camera.xAxis.z - Double(d.x) * camera.yAxis.z) / max(0.00001, Double(d.length))
                    if dot < -1e-7 { continue }
                    let side = [foot[i], foot[j], top[j], top[i]]
                    let sideColor = passive && rect && ends.contains(i) ? 0xA4B2B5 : color[1]
                    c.fillPoly(side, ink(sideColor))
                    c.fillPoly(side, ink(0xFFFFFF, 0.04 + CGFloat(dot) * 0.16))
                    if rect { c.stroke(side, ink(0x050F1B, 0.27), 0.7, close: true) }
                }
                if !camera.edgeOn {
                    c.saveGState()
                    c.path(outline, close: true)
                    c.clip()
                    let bounds = CGRect.enclosing(outline)
                    c.gradient(bounds.corners[0], bounds.corners[2], color.map { ink($0) })
                    if exterior, bounds.width > 10 && bounds.height > 8 {
                        let bevel = min(4, max(1.1, camera.scale * 0.1))
                        c.stroke(outline, ink(0xD8EDFF, 0.22), bevel, close: true)
                    }
                    if passive && rect {
                        for i in ends {
                            let j = (i + 1) % 4
                            let d = (outline[(i + 3) % 4] - outline[i]) * 0.16
                            c.fillPoly([outline[i], outline[j], outline[j] + d, outline[i] + d], ink(0xC2CBCD))
                        }
                    } else if exterior, !metal,
                        let pin = part.pads.first(where: { $0.number == "1" || $0.number == "A1" }),
                        body.padded(0.45).contains((pin.p - part.origin).rotated(-part.angle))
                    {
                        let mark = part.center + (pin.p - part.center) * 0.74
                        c.dot(
                            mark.applying(camera.transform(level + part.extrusion)),
                            max(0.85, min(0.16, body.width * 0.07) * camera.scale), ink(0xE1E5D9))
                    }
                    c.restoreGState()
                }
                c.stroke(outline, rim, lit ? 1.5 : 0.65, close: true)
            }
            c.restoreGState()
        }
    }
}

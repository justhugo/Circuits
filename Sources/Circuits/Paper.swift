#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

struct PaperDrawing {
    let sheet: Sheet
    let camera: Projection
    let options: ViewOptions
    var px: CGFloat { 1 / camera.scale }
    var active: String? { options.net }
    var accent: CGColor { ink(options.contrast ? 0x942A00 : 0xD55718) }
    var base: CGColor { ink(0x172837) }
    var emerald: CGColor { ink(options.contrast ? 0x00564C : 0x087F73) }

    func hit(_ q: CGPoint) -> Hit? {
        let p = q.applying(camera.transform().inverted())
        for n in sheet.notes where !n.net.isEmpty && n.box.padded(px * 3).contains(p) {
            return Hit(.net(n.net), n.net)
        }
        for s in sheet.symbols {
            for pin in s.pins where !pin.hidden && !pin.net.isEmpty && p.distance(pin.p, pin.end) < min(1, px * 4) {
                return Hit(.net(pin.net), "\(s.ref) · \(pin.number)    \(pin.net)", alternate: .part(s.ref))
            }
            if s.box.padded(px * 2).contains(p) || s.notes.contains(where: { $0.box.contains(p) }) {
                return Hit(.part(s.ref), "\(s.ref)   \(s.value)")
            }
        }
        for wire in sheet.wires where !wire.net.isEmpty && p.distance(wire.a, wire.b) < px * 4 {
            return Hit(.net(wire.net), wire.net)
        }
        for l in sheet.links where l.box.padded(2).contains(p) {
            if let n = l.pins.first(where: { $0.box.contains(p) }) { return Hit(.net(n.net), n.net) }
            return Hit(nil, "Open \(l.name)", link: l.file)
        }
        return nil
    }
    private func draw(_ c: CGContext, _ n: Note, lit: Bool = false) {
        let large = n.kind == .text && n.size >= 2
        var color = base
        var weight: NSFont.Weight = .regular
        var size = n.size * 1.28
        var badge: CGColor?
        var p = n.p
        switch n.kind {
        case .tag, .label:
            color = emerald
            weight = .semibold
            if n.kind == .tag {
                badge = ink(0xDDEFE8)
                p = p + CGPoint((0.5 - n.anchor) * n.size, 0).rotated(n.angle)
            }
        case .heading, .ref: weight = .bold
        case .number:
            color = ink(options.contrast ? 0x2F3C4D : 0x64768B)
            size *= 0.88
        case .pin:
            weight = .medium
            size *= 0.97
        case .value: color = ink(0x425871)
        case .text:
            if large { weight = .bold } else { color = ink(0x465360) }
        }
        if lit || n.net == active || (!n.net.isEmpty && options.hover == .net(n.net)) {
            color = accent
            if n.kind == .tag { badge = ink(0xFDE3BE) }
        }
        c.label(
            n.text, p, size, color, weight, anchor: n.anchor, vertical: n.vertical, angle: n.angle,
            mono: n.kind == .number || n.kind == .ref, badge: badge, serif: large)
    }
    private func figure(_ c: CGContext, _ g: Figure, _ color: CGColor) {
        if g.filled { c.fillPoly(g.points, ink(0xE9EFF0)) }
        c.stroke(g.points, color, max(g.width > 0 ? g.width : 0.23, px * 0.84), close: g.closed)
    }
    func render(_ c: CGContext) {
        c.saveGState()
        c.concatenate(camera.transform())
        c.setLineCap(.round)
        c.setLineJoin(.round)
        for g in sheet.graphics { figure(c, g, ink(0x637B88)) }
        for link in sheet.links {
            let lit = link.pins.contains { $0.net == active }
            c.rounded(link.box, 1.35, ink(0xEEF3F3), stroke: lit ? accent : ink(0x678996), lineWidth: max(px, 0.34))
            for n in link.notes + link.pins { draw(c, n) }
            let center = CGPoint(link.box.maxX - 5, link.box.minY + 5)
            let d = min(1.6, link.box.width * 0.08, link.box.height * 0.08)
            c.stroke([center + CGPoint(-d, d), center + CGPoint(d, -d)], ink(0x90ADB2), 0.42)
            c.stroke([center + CGPoint(-d, -d), center + CGPoint(d, -d), center + CGPoint(d, d)], ink(0x90ADB2), 0.42)
        }
        let targeted = sheet.symbols.first { $0.ref == options.part }?.nets ?? []
        var junctionNets = Set<String>()
        func key(_ p: CGPoint) -> String { "\(p.x)/\(p.y)" }
        for wire in sheet.wires where wire.a != wire.b {
            let lit = active == wire.net || options.hover == .net(wire.net) || targeted.contains(wire.net)
            let w = max(wire.width > 0 ? wire.width : 0.2, px * 0.82)
            if lit {
                c.stroke([wire.a, wire.b], ink(0xFFAB3D, 0.33), w + px * 4)
                junctionNets.insert(key(wire.a))
                junctionNets.insert(key(wire.b))
            }
            let quiet = active != nil || options.part != nil
            let col = lit ? accent : (wire.bus ? ink(0x4A65AC) : ink(0x168374, quiet ? 0.42 : 1))
            c.stroke([wire.a, wire.b], col, lit ? max(w, px * 1.7) : (wire.bus ? w * 2 : w))
        }
        for p in sheet.junctions { c.dot(p, max(0.48, px * 1.34), junctionNets.contains(key(p)) ? accent : emerald) }
        for p in sheet.crosses {
            for v: CGFloat in [-0.52, 0.52] {
                c.stroke([p + CGPoint(-0.52, v), p + CGPoint(0.52, -v)], ink(0x9198A4), max(px * 0.8, 0.18))
            }
        }
        for s in sheet.symbols {
            let selected = s.ref == options.part || options.hover == .part(s.ref)
            let lit = selected || (active.map(s.nets.contains) ?? false)
            if lit {
                c.rounded(s.box.padded(1.1), 1, ink(0xFFC956, 0.22), stroke: ink(0xEC8025, 0.7), lineWidth: px * 1.6)
            }
            if s.dnp {
                c.saveGState()
                c.setAlpha(0.46)
            }
            if s.shapes.isEmpty && s.pins.isEmpty {
                c.rounded(s.box, 0.3, ink(0xFCE4D6), stroke: accent, lineWidth: px)
                c.label("?", s.box.center, 2, accent)
            }
            for shape in s.shapes { figure(c, shape, selected ? accent : base) }
            for pin in s.pins where !pin.hidden {
                let highlight = pin.net == active || options.hover == .net(pin.net)
                c.stroke([pin.p, pin.end], highlight ? accent : base, max(0.21, px * (highlight ? 2 : 0.85)))
                for note in pin.notes { draw(c, note, lit: highlight) }
            }
            for n in s.notes { draw(c, n, lit: lit && n.kind == .ref) }
            if s.dnp {
                c.stroke([s.box.corners[0], s.box.corners[2]], accent, 0.3)
                c.restoreGState()
            }
        }
        for n in sheet.notes { draw(c, n) }
        c.restoreGState()
    }
}

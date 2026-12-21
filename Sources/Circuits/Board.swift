import CoreGraphics
import Foundation

enum Selection: Equatable, Hashable {
    case part(String)
    case net(String)
    var name: String {
        switch self {
        case .part(let n), .net(let n): return n
        }
    }
    var isPart: Bool {
        if case .part = self { return true }
        return false
    }
}

struct Route {
    var points: [CGPoint]
    var width: CGFloat
    var net: String
    var layer: String
    var length: CGFloat { zip(points, points.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length } }
}
struct Island {
    var net: String
    var layer: String
    var points: [CGPoint]
    var filled: Bool
}
struct Pad {
    var ref: String
    var number: String
    var net: String
    var p: CGPoint
    var w, h: CGFloat
    var angle: CGFloat
    var shape: String
    var rounding: CGFloat
    var drill: CGSize
    var layers: [String]
    var bounds: CGRect { .enclosing(CGPoint.zero.box(w, h).corners.map { p + $0.rotated(angle) }) }
    func contains(_ q: CGPoint, slack: CGFloat) -> Bool {
        let d = (q - p).rotated(-angle)
        if shape == "circle" { return d.length <= w / 2 + slack }
        return abs(d.x) <= w / 2 + slack && abs(d.y) <= h / 2 + slack
    }
}
struct Part {
    var ref, value, footprint, layer: String
    var fields: [String: String]
    var origin: CGPoint
    var angle: CGFloat
    var body: CGRect  // local fabrication outline or pad extent
    var panels: [CGRect]
    var pads: [Pad]
    var dnp: Bool
    var declaredHeight: PackageHeight?
    var model: String
    var roundBody: Bool
    var corners: [CGPoint] { body.corners.map { origin + $0.rotated(angle) } }
    var center: CGPoint { origin + body.center.rotated(angle) }
    var bounds: CGRect { pads.reduce(.enclosing(corners)) { $0.union($1.bounds) } }
    var nets: Set<String> { Set(pads.map(\.net).filter(\.connected)) }
    func contains(_ q: CGPoint) -> Bool { panels.contains { $0.contains((q - origin).rotated(-angle)) } }
}
struct Legend {
    var layer, text: String
    var p: CGPoint
    var angle, size: CGFloat
    var mirror: Bool
}
struct Board {
    let url: URL
    var title = "", revision = ""
    var layers = [String]()
    var thickness: CGFloat = 0
    var stackThickness: CGFloat?
    var layerDepths: [CGFloat] = []
    var physicalThickness: CGFloat { thickness > 0 ? thickness : (stackThickness ?? 0.8) }
    var thicknessSource: String { thickness > 0 ? "KiCad" : (stackThickness != nil ? "Layer stack" : "Default") }
    func depth(override: CGFloat?, extra: CGFloat) -> CGFloat {
        let t = override.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? physicalThickness
        return t + max(0, extra) * max(bounds.width, bounds.height)
    }
    var copper = [String: CGFloat]()
    var tracks = [Route]()
    var parts = [Part]()
    var pads = [Pad]()
    var vias = [Pad]()
    var zones = [Island]()
    var graphics = [Figure]()
    var legends = [Legend]()
    var edges = [[CGPoint]]()
    var bounds = CGRect.null
    var assemblyBounds = CGRect.null
    var frontHeight: CGFloat = 0
    var backHeight: CGFloat = 0
    var nets = [String]()
    var pinNets = [String: [String: String]]()
    var traces = [String: [Route]]()
    var lands = [String: [Pad]]()
    var instances = [String: [Part]]()
    var drillings = [String: [Pad]]()
    var issues = [String]()

    init(_ file: URL, _ root: Form, bom: [String: [CGFloat]] = [:]) throws {
        guard root.key == "kicad_pcb" else { throw ReadError("This is not a KiCad PCB file.") }
        url = file
        title = root.one("title_block")?.s("title") ?? ""
        revision = root.one("title_block")?.s("rev") ?? ""
        thickness = root.one("general")?.number("thickness") ?? 0
        for k in root.one("layers")?.children ?? [] where k.v().hasSuffix(".Cu") && !layers.contains(k.v()) {
            layers.append(k.v())
        }
        if layers.isEmpty { layers = ["F.Cu", "B.Cu"] }
        let stack = root.one("setup")?.one("stackup")?.all("layer") ?? []
        // The viewer represents the outer faces as the board surfaces. Locate
        // inner copper by its centreline. Skip legends and paste layers.
        var z: CGFloat = 0
        var centers = [CGFloat]()
        var stackNames = [String]()
        var valid = true
        var dielectricAfter = Set<Int>()
        for k in stack {
            let id = k.v()
            let metal = layers.contains(id)
            let substrate =
                id.lowercased().hasPrefix("dielectric") || ["core", "prepreg"].contains(k.s("type").lowercased())
            guard metal || substrate || id.hasSuffix(".Mask") else { continue }
            let sheets = k.all("thickness").map { $0.n() }
            let t = sheets.reduce(0, +)
            if metal || substrate {
                if sheets.isEmpty || sheets.contains(where: { $0 <= 0 }) { valid = false }
            }
            if substrate && t > 0 { dielectricAfter.insert(centers.count) }
            if metal {
                if t > 0 { copper[id] = t }
                centers.append(z + t / 2)
                stackNames.append(id)
            }
            z += max(0, t)
        }
        if valid && stackNames == layers && z > 0 && centers.count >= 2
            && (1..<centers.count).allSatisfy(dielectricAfter.contains)
        {
            stackThickness = z
            layerDepths = centers.map { $0 / z }
            layerDepths[0] = 0
            layerDepths[layerDepths.count - 1] = 1
        }
        var ids = ["0": ""]
        for k in root.all("net") where k.values.count > 1 { ids[k.v()] = k.v(1) }
        func net(_ k: Form) -> String {
            if let n = k.one("net") {
                if n.values.count > 1 { return n.v(1) }
                if let name = ids[n.v()] { return name }
                return n.v()
            }
            return k.s("net_name")
        }
        var edgeSegments = [[CGPoint]]()
        var custom = 0
        func addGraphic(_ form: Form, map: (CGPoint) -> CGPoint = { $0 }) {
            guard let fig = Figure(form, map: map) else { return }
            if fig.layer == "Edge.Cuts" {
                if fig.closed { edges.append(fig.points) } else { edgeSegments.append(fig.points) }
            } else if fig.layer.hasSuffix(".SilkS") || fig.layer.hasSuffix(".Cu") {
                graphics.append(fig)
            }
        }
        for k in root.children {
            switch k.key {
            case "segment", "arc":
                let path =
                    k.key == "arc" ? arcPoints(k.p("start"), k.p("mid"), k.p("end")) : [k.p("start"), k.p("end")]
                tracks.append(
                    Route(points: path, width: max(0.001, k.number("width")), net: net(k), layer: k.s("layer")))
            case "via":
                let d = k.number("size", 0.6)
                let hole = k.number("drill", d * 0.5)
                let span = k.one("layers")?.values ?? []
                var through = layers
                if let lo = layers.firstIndex(of: span.first ?? ""), let hi = layers.firstIndex(of: span.last ?? "") {
                    through = Array(layers[min(lo, hi)...max(lo, hi)])
                }
                vias.append(
                    Pad(
                        ref: "", number: "", net: net(k), p: k.p(), w: d, h: d, angle: 0, shape: "circle", rounding: 0,
                        drill: CGSize(width: hole, height: hole), layers: through))
            case "zone":
                guard k.one("keepout") == nil else { continue }
                let fills = k.all("filled_polygon")
                for poly in (fills.isEmpty ? k.all("polygon") : fills) {
                    let points = poly.points
                    var target = [poly.s("layer").or(k.s("layer"))]
                    if target == [""] { target = k.one("layers")?.values ?? [] }
                    if target.contains("*.Cu") { target = layers }
                    for l in target where layers.contains(l) && points.count >= 3 {
                        zones.append(Island(net: net(k), layer: l, points: points, filled: !fills.isEmpty))
                    }
                }
            case "module", "footprint":
                let pos = k.p()
                let angle = k.angle
                let side = k.s("layer").or("F.Cu")
                let fields = k.fields
                let ref = fields["Reference"] ?? k.v()
                func world(_ point: CGPoint) -> CGPoint { pos + point.rotated(angle) }
                var localBody = CGRect.null
                var localPads = CGRect.null
                var panels = [CGRect]()
                var pins = [Pad]()
                for f in k.children {
                    if f.key == "pad" {
                        var ls = f.one("layers")?.values ?? [side]
                        if ls.contains("*.Cu") { ls = layers }
                        if ls.contains("F&B.Cu") { ls = ["F.Cu", "B.Cu"] }
                        ls = ls.filter { layers.contains($0) }
                        guard !ls.isEmpty else { continue }
                        let size = f.p("size")
                        let drill = f.one("drill")
                        let dw = drill?.n(drill?.v() == "oval" ? 1 : 0) ?? 0
                        let dh = drill?.n(2, dw) ?? dw
                        let pad = Pad(
                            ref: ref, number: f.v(), net: net(f), p: world(f.p()), w: abs(size.x), h: abs(size.y),
                            angle: f.angle,
                            shape: f.v(2), rounding: f.number("roundrect_rratio", 0.2),
                            drill: CGSize(width: dw, height: dh), layers: ls)
                        if ["custom", "trapezoid", "chamfered_rect"].contains(pad.shape) { custom += 1 }
                        pins.append(pad)
                        let pts = CGPoint.zero.box(pad.w, pad.h).corners.map { f.p() + $0.rotated(pad.angle - angle) }
                        localPads = localPads.union(.enclosing(pts))
                        if !pad.number.isEmpty && !pad.net.isEmpty { pinNets[ref, default: [:]][pad.number] = pad.net }
                    } else if f.key.hasPrefix("fp_") || f.key == "property" {
                        if f.s("layer").hasSuffix(".Fab"), let fig = Figure(f) {
                            let region = CGRect.enclosing(fig.points)
                            localBody = localBody.union(region)
                            if f.key == "fp_rect" && !region.isEmpty { panels.append(region) }
                        }
                        if f.s("layer").hasSuffix(".SilkS") && ["fp_text", "property"].contains(f.key) && !f.hidden {
                            let label = f.v(1).replacingOccurrences(of: "$" + "{REFERENCE}", with: ref)
                                .replacingOccurrences(of: "%R", with: ref)
                            legends.append(
                                Legend(
                                    layer: f.s("layer"), text: label, p: world(f.p()), angle: f.angle,
                                    size: f.one("effects")?.one("font")?.p("size").y ?? 1,
                                    mirror: f.s("layer").hasPrefix("B.")))
                        } else {
                            addGraphic(f, map: world)
                        }
                    }
                }
                if localBody.isNull || localBody.isEmpty { localBody = localPads }
                if localBody.isNull { localBody = CGPoint.zero.box(0.8, 0.8) }
                if panels.isEmpty || panels.reduce(CGRect.null, { $0.union($1) }) != localBody { panels = [localBody] }
                parts.append(
                    Part(
                        ref: ref, value: fields["Value"] ?? "", footprint: k.v(), layer: side, fields: fields,
                        origin: pos,
                        angle: angle, body: localBody, panels: panels, pads: pins,
                        dnp: k.one("attr")?.values.contains("dnp") == true || k.s("dnp") == "yes",
                        declaredHeight: PackageHeight.read(fields) ?? PackageHeight.fromBOM(bom[ref], body: localBody),
                        model: k.s("model"),
                        roundBody: k.all("fp_circle").contains { f in
                            f.s("layer").hasSuffix(".Fab")
                                && (f.p("end") - f.p("center")).length * 2 >= max(localBody.width, localBody.height)
                                    * 0.95
                        }))
                pads += pins
            case "gr_text":
                legends.append(
                    Legend(
                        layer: k.s("layer"), text: k.v(), p: k.p(), angle: k.angle,
                        size: k.one("effects")?.one("font")?.p("size").y ?? 1,
                        mirror: k.one("effects")?.one("justify")?.values.contains("mirror") == true))
            default:
                if k.key.hasPrefix("gr_") { addGraphic(k) }
            }
        }
        if custom > 0 { issues.append("\(custom) special pad shape(s) use their bounding size.") }
        if zones.contains(where: { !$0.filled }) { issues.append("Dashed zones have no saved copper fill.") }
        // Join unordered and reversed Edge.Cuts strokes. Close only actual loops.
        while var line = edgeSegments.popLast() {
            while let tail = line.last, let start = line.first, (tail - start).length > 0.002 {
                guard
                    let i = edgeSegments.firstIndex(where: {
                        ($0.first! - tail).length < 0.002 || ($0.last! - tail).length < 0.002
                    })
                else { break }
                var next = edgeSegments.remove(at: i)
                if (next[0] - tail).length >= 0.002 { next.reverse() }
                line += next.dropFirst()
            }
            if line.count > 2 && (line[0] - line.last!).length < 0.002 { edges.append(line) }
            bounds = bounds.union(.enclosing(line))
        }
        for edge in edges { bounds = bounds.union(.enclosing(edge)) }
        if edges.isEmpty || bounds.isEmpty {
            for p in parts { bounds = bounds.union(p.bounds) }
            for t in tracks { bounds = bounds.union(.enclosing(t.points)) }
            for z in zones { bounds = bounds.union(.enclosing(z.points)) }
            for g in graphics { bounds = bounds.union(.enclosing(g.points)) }
            for v in vias { bounds = bounds.union(v.bounds) }
            guard !bounds.isNull else { throw ReadError("This board has no visible geometry.") }
            bounds = bounds.padded(1)
            edges = [bounds.corners]
            issues.append("No closed board outline. Showing the drawing bounds.")
        }
        assemblyBounds = parts.reduce(bounds) { $0.union($1.bounds) }
        for part in parts where part.hasBody {
            frontHeight = max(frontHeight, part.extrusion)
            backHeight = max(backHeight, -part.extrusion)
        }
        parts.sort { $0.ref.before($1.ref) }
        let names = pads.map(\.net) + tracks.map(\.net) + vias.map(\.net) + zones.map(\.net)
        nets = Set(names.filter(\.connected)).sorted { $0.before($1) }
        traces = Dictionary(grouping: tracks, by: \.layer)
        instances = Dictionary(grouping: parts, by: \.layer)
        for pad in pads { for l in pad.layers { lands[l, default: []].append(pad) } }
        for via in vias { for l in via.layers { drillings[l, default: []].append(via) } }
    }
    func region(_ target: Selection) -> CGRect {
        switch target {
        case .part(let name): return parts.first { $0.ref == name }?.bounds ?? .null
        case .net(let name):
            var r = CGRect.null
            for p in pads where p.net == name { r = r.union(p.bounds) }
            for t in tracks where t.net == name { r = r.union(.enclosing(t.points)) }
            for v in vias where v.net == name { r = r.union(v.bounds) }
            return r
        }
    }
}

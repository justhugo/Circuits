import CoreGraphics
import Foundation

struct Note {
    enum Kind { case text, ref, value, label, tag, pin, number, heading }
    var text: String
    var p: CGPoint
    var size: CGFloat
    var kind: Kind
    var anchor: CGFloat = 0.5
    var vertical: CGFloat = 0.5
    var angle: CGFloat = 0
    var net = ""
    init(_ text: String, _ p: CGPoint, _ size: CGFloat, _ kind: Kind, _ anchor: CGFloat = 0.5, _ angle: CGFloat = 0) {
        self.text = text
        self.p = p
        self.size = size
        self.kind = kind
        self.anchor = anchor
        self.angle = angle
    }
    init(_ k: Form, _ kind: Kind, _ value: String? = nil) {
        let justify = k.one("effects")?.one("justify")?.values ?? []
        let scale = k.one("effects")?.one("font")?.p("size").y ?? 1.27
        self.init(value ?? k.v(), k.p(), scale, kind)
        anchor = justify.contains("left") ? 0 : (justify.contains("right") ? 1 : 0.5)
        vertical = justify.contains("top") ? 0 : (justify.contains("bottom") ? 1 : 0.5)
        angle = abs(sin(k.angle)) > 0.5 ? -.pi / 2 : 0
        if kind == .tag || kind == .label { net = text }
    }
    var box: CGRect {
        let width = max(1.5, CGFloat(text.count) * size * 0.84)
        let height = size * 1.65
        let offset = CGPoint(width * (0.5 - anchor), height * (0.5 - vertical))
        return (p + offset.rotated(angle)).box(angle == 0 ? width : height, angle == 0 ? height : width)
    }
}
struct Wire {
    var a, b: CGPoint
    var width: CGFloat
    var net = ""
    var bus = false
}
struct Pin {
    var p, end: CGPoint
    var number, name: String
    var notes: [Note]
    var net = ""
    var hidden = false
}
struct Symbol {
    var ref, value: String
    var fields: [String: String]
    var shapes = [Figure]()
    var pins = [Pin]()
    var notes = [Note]()
    var box = CGRect.null
    var dnp = false
    var nets: Set<String> { Set(pins.map(\.net).filter(\.connected)) }
    init(_ k: Form, _ lib: Form?) {
        fields = k.fields
        ref = fields["Reference"] ?? "?"
        value = fields["Value"] ?? k.s("lib_id")
        dnp = k.s("dnp") == "yes"
        let origin = k.p()
        let angle = k.angle
        let unit = k.s("unit").or("1")
        let mirror = k.s("mirror")
        func world(_ p: CGPoint) -> CGPoint {
            var v = CGPoint(p.x, -p.y).rotated(angle)
            if mirror == "x" { v.y = -v.y }
            if mirror == "y" { v.x = -v.x }
            return origin + v
        }
        for f in k.all("property") where !f.hidden && f.v(1) != "~" {
            let kind: Note.Kind = f.v() == "Reference" ? .ref : (f.v() == "Value" ? .value : .text)
            var note = Note(f, kind, f.v(1))
            if abs(sin(angle)) > 0.5 { note.angle = note.angle == 0 ? -.pi / 2 : 0 }
            notes.append(note)
        }
        let showNames = lib?.one("pin_names")?.hidden != true
        let showNumbers = lib?.one("pin_numbers")?.hidden != true
        let offset = lib?.one("pin_names")?.number("offset", 1) ?? 1
        let style = k.s("convert").or(k.s("body_style")).or("1")
        for sub in lib?.all("symbol") ?? [] {
            let ids = sub.v().components(separatedBy: "_")
            if ids.count >= 3 && (!["0", unit].contains(ids[ids.count - 2]) || !["0", style].contains(ids.last!)) {
                continue
            }
            for item in sub.children {
                if item.key == "pin" {
                    let a = item.p()
                    let b = a + CGPoint(item.number("length"), 0).rotated(-item.angle)
                    let start = world(a)
                    let end = world(b)
                    let d = end - start
                    let dir = d * (1 / max(0.001, d.length))
                    let vertical = abs(d.y) > abs(d.x)
                    let align: CGFloat = (vertical ? d.y < 0 : d.x > 0) ? 0 : 1
                    let turn: CGFloat = vertical ? -.pi / 2 : 0
                    let num = item.s("number")
                    let name = item.s("name")
                    var labels = [Note]()
                    if showNames && name != "~" && !name.isEmpty {
                        let size = item.one("name")?.one("effects")?.one("font")?.p("size").y ?? 1.27
                        let label =
                            offset > 0
                            ? end + dir * offset
                            : (start + end) * 0.5 + (vertical ? CGPoint(-size, 0) : CGPoint(0, -size))
                        labels.append(Note(name, label, size, .pin, offset > 0 ? align : 0.5, turn))
                    }
                    if showNumbers && num != "~" && !num.isEmpty {
                        let size = item.one("number")?.one("effects")?.one("font")?.p("size").y ?? 1.15
                        let direction: CGFloat = showNames && offset == 0 ? 1 : -1
                        let p =
                            (start + end) * 0.5
                            + (vertical ? CGPoint(direction * size * 0.9, 0) : CGPoint(0, direction * size * 0.9))
                        labels.append(Note(num, p, size, .number, 0.5, turn))
                    }
                    pins.append(Pin(p: start, end: end, number: num, name: name, notes: labels, hidden: item.hidden))
                } else if item.key == "text" {
                    var note = Note(item, .text)
                    note.p = world(item.p())
                    notes.append(note)
                } else if let g = Figure(item, map: world) {
                    shapes.append(g)
                    box = box.union(.enclosing(g.points))
                }
            }
        }
        if box.isNull { box = origin.box(3, 3) }
        if box.width < 0.25 || box.height < 0.25 { box = box.padded(0.5) }
    }
}

struct SheetLink {
    var name, file: String
    var box: CGRect
    var pins: [Note]
    var notes: [Note]
}

// Equal endpoints and explicit junctions join. An interior crossing alone
// must never merge two wires. Use micrometre keys to absorb rotation noise.
private struct Site: Hashable {
    let x, y: Int
    init(_ p: CGPoint) {
        x = Int((p.x * 1000).rounded())
        y = Int((p.y * 1000).rounded())
    }
}
private struct Circuit {
    var parent = [Site: Site]()
    mutating func find(_ key: Site) -> Site {
        var k = key
        while let p = parent[k], p != k { k = p }
        parent[key] = k
        return k
    }
    mutating func join(_ a: Site, _ b: Site) {
        let root = find(a)
        let tail = find(b)
        if root != tail { parent[tail] = root }
    }
}

struct Sheet {
    let url: URL
    var title: String
    var pageName: String
    var notes = [Note]()
    var symbols = [Symbol]()
    var links = [SheetLink]()
    var wires = [Wire]()
    var junctions = [CGPoint]()
    var crosses = [CGPoint]()
    var graphics = [Figure]()
    var bounds = CGRect.null
    var nets = Set<String>()
    var refs = Set<String>()
    var issues = [String]()

    init(_ file: URL, _ root: Form) throws {
        guard root.key == "kicad_sch" else { throw ReadError("This is not a KiCad schematic.") }
        url = file
        title = root.one("title_block")?.s("title") ?? ""
        pageName = (title.components(separatedBy: " / ").last ?? "").trimmed.or(file.stem)
        var library = [String: Form]()
        for l in root.one("lib_symbols")?.all("symbol") ?? [] { library[l.v()] = l }
        for k in root.children {
            switch k.key {
            case "symbol":
                let lib = library[k.s("lib_name")] ?? library[k.s("lib_id")]
                let s = Symbol(k, lib)
                if lib == nil { issues.append("Missing embedded symbol for \(s.ref).") }
                symbols.append(s)
                refs.insert(s.ref)
                bounds = bounds.union(s.box)
                for p in s.pins { bounds = bounds.union(p.p.box(1, 1)) }
                for n in s.notes { bounds = bounds.union(n.box) }
            case "wire", "bus":
                let pts = k.points
                for (a, b) in zip(pts, pts.dropFirst()) {
                    wires.append(Wire(a: a, b: b, width: k.width, bus: k.key == "bus"))
                }
                bounds = bounds.union(.enclosing(pts))
            case "bus_entry":
                wires.append(Wire(a: k.p(), b: k.p() + k.p("size"), width: k.width, bus: true))
            case "junction": junctions.append(k.p())
            case "no_connect": crosses.append(k.p())
            case "label", "global_label", "hierarchical_label", "text", "text_box":
                if !k.hidden {
                    notes.append(Note(k, k.key.hasPrefix("text") ? .text : (k.key == "label" ? .label : .tag)))
                }
            case "sheet":
                let size = k.p("size")
                let box = CGRect(origin: k.p(), size: CGSize(width: size.x, height: size.y))
                let props = k.all("property")
                let name = props.first { $0.v().lowercased().replacingOccurrences(of: " ", with: "") == "sheetname" }
                let path = props.first { $0.v().lowercased().replacingOccurrences(of: " ", with: "") == "sheetfile" }
                var labels = [Note]()
                if let name, !name.hidden { labels.append(Note(name, .heading, name.v(1))) }
                if let path, !path.hidden { labels.append(Note(path, .number, path.v(1))) }
                let pins = k.all("pin").map { pin -> Note in
                    var n = Note(pin, .pin)
                    n.net = pin.v()
                    if abs(pin.p().x - box.minX) < 0.01 {
                        n.anchor = 0
                        n.p.x += 1.6
                    }
                    if abs(pin.p().x - box.maxX) < 0.01 {
                        n.anchor = 1
                        n.p.x -= 1.6
                    }
                    return n
                }
                links.append(
                    SheetLink(name: name?.v(1) ?? "", file: path?.v(1) ?? "", box: box, pins: pins, notes: labels))
                for pin in k.all("pin") { wires.append(Wire(a: pin.p(), b: pin.p(), width: 0, net: pin.v())) }
                bounds = bounds.union(box.padded(5))
            default:
                if let g = Figure(k) {
                    graphics.append(g)
                    bounds = bounds.union(.enclosing(g.points))
                }
            }
        }
        for n in notes { bounds = bounds.union(n.box) }
        if bounds.isNull {
            bounds = CGRect(x: 0, y: 0, width: 297, height: 210)
            notes.append(Note("Empty sheet", bounds.center, 4, .text))
        }
        if root.one("image") != nil { issues.append("Embedded raster images are omitted.") }
    }
    mutating func connect(to board: Board?) {
        var network = Circuit()
        var sites = Set(junctions.map(Site.init))
        var names = [(Site, String)]()
        for wire in wires where !wire.bus {
            let a = Site(wire.a)
            let b = Site(wire.b)
            sites.insert(a)
            sites.insert(b)
            network.join(a, b)
            if !wire.net.isEmpty { names.append((a, wire.net)) }
        }
        for n in notes where !n.net.isEmpty {
            sites.insert(Site(n.p))
            names.append((Site(n.p), n.net))
        }
        var pinNames = [(Site, String)]()
        for s in symbols {
            for pin in s.pins {
                let site = Site(pin.p)
                sites.insert(site)
                if let name = board?.pinNets[s.ref]?[pin.number], name.connected {
                    pinNames.append((site, name))
                } else if s.ref.hasPrefix("#PWR") {
                    names.append((site, s.value))
                }
            }
        }
        let rows = Dictionary(grouping: sites, by: \.y)
        let cols = Dictionary(grouping: sites, by: \.x)
        for wire in wires where !wire.bus {
            let a = Site(wire.a)
            let b = Site(wire.b)
            if a.x == b.x {
                for p in cols[a.x] ?? [] where min(a.y, b.y) < p.y && p.y < max(a.y, b.y) { network.join(a, p) }
            } else if a.y == b.y {
                for p in rows[a.y] ?? [] where min(a.x, b.x) < p.x && p.x < max(a.x, b.x) { network.join(a, p) }
            } else {
                for p in sites where CGPoint(CGFloat(p.x) / 1000, CGFloat(p.y) / 1000).distance(wire.a, wire.b) < 0.0005
                { network.join(a, p) }
            }
        }
        var bySite = [Site: String]()
        for (site, name) in names + pinNames { bySite[network.find(site)] = name }
        func name(_ point: CGPoint) -> String { bySite[network.find(Site(point))] ?? "" }
        for i in wires.indices where !wires[i].bus { wires[i].net = name(wires[i].a) }
        for i in notes.indices where !notes[i].net.isEmpty { notes[i].net = name(notes[i].p) }
        for i in symbols.indices {
            for j in symbols[i].pins.indices { symbols[i].pins[j].net = name(symbols[i].pins[j].p) }
        }
        nets = Set(bySite.values.filter(\.connected))
    }
    func contains(_ target: Selection) -> Bool {
        target.isPart ? refs.contains(target.name) : nets.contains(target.name)
    }
    func region(_ target: Selection) -> CGRect {
        var rect = CGRect.null
        if case .part(let name) = target {
            for s in symbols where s.ref == name { rect = rect.union(s.box.padded(6)) }
        } else {
            for w in wires where w.net == target.name { rect = rect.union(.enclosing([w.a, w.b])) }
            for n in notes where n.net == target.name { rect = rect.union(n.box) }
            for s in symbols where s.nets.contains(target.name) { rect = rect.union(s.box) }
        }
        return rect
    }
}

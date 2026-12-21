import AppKit

func standardsTests() throws {
    let url = URL(fileURLWithPath: "Example.kicad_pcb")
    let source = #"""
          (kicad_pcb (layers (0 "F.Cu" signal) (31 "B.Cu" signal))
            (net 1 "Clock \"Out\"")
            (gr_rect (start 0 0) (end 15 10) (layer "Edge.Cuts"))
            (footprint "R" (layer "B.Cu") (at 5 5 90) (fp_text reference "R1")
              (pad "1" smd rect (at 1 0 90) (size 2 1) (layers "B.Cu") (net 1 "Clock \"Out\"")))
            (via (at 5 5) (size 0.8) (drill 0.4) (layers "F.Cu" "B.Cu") (net 1))
            (arc (start 0 0) (mid 1 1) (end 2 0) (width 0.2) (layer "F.Cu") (net 1)))
        """#
    let b = try Board(url, Form.parse(Data(source.utf8)))
    precondition(b.pads[0].p == CGPoint(5, 4))
    precondition(b.nets == ["Clock \"Out\""] && b.vias[0].net == b.tracks[0].net)
    precondition(abs(b.tracks[0].length - .pi) < 0.001)
    precondition(b.bounds.size == CGSize(width: 15, height: 10))
    for bad in ["", "(kicad_sch", ")", "(a \"not closed)", String(repeating: "(", count: 200)] {
        do {
            _ = try Form.parse(Data(bad.utf8))
            preconditionFailure("Accepted malformed input")
        } catch is ReadError {}
    }
    let wires = """
        (kicad_sch (label "A" (at 0 0)) (label "B" (at 5 -5))
          (wire (pts (xy 0 0) (xy 10 0)))
          (wire (pts (xy 5 -5) (xy 5 5)))
          (wire (pts (xy 2 0) (xy 2 -2))) )
        """
    var wireSheet = try Sheet(url, Form.parse(Data(wires.utf8)))
    wireSheet.connect(to: nil)
    precondition(wireSheet.wires.map(\.net) == ["A", "B", "A"])
    let joined = wires.dropLast() + " (junction (at 5 0)))"
    var junction = try Sheet(url, Form.parse(Data(joined.utf8)))
    junction.connect(to: nil)
    precondition(junction.nets.count == 1)
    let frame = CGRect(x: 0, y: 0, width: 768, height: 600)
    precondition(b.physicalThickness == 0.8 && b.thicknessSource == "Default")
    let stack = """
        (kicad_pcb (layers (0 "F.Cu" signal) (2 "In1.Cu" signal) (4 "In2.Cu" signal) (31 "B.Cu" signal))
            (setup (stackup (layer "F.Cu" (thickness 0.02)) (layer "dielectric 1" (thickness 0.10))
            (layer "In1.Cu" (thickness 0.02)) (layer "dielectric 2" (thickness 0.22) (thickness 0.30))
            (layer "In2.Cu" (thickness 0.02)) (layer "dielectric 3" (thickness 0.10)) (layer "B.Cu" (thickness 0.02))))
            (gr_rect (start 0 0) (end 20 15) (layer "Edge.Cuts")))
        """
    let stackBoard = try Board(url, Form.parse(Data(stack.utf8)))
    precondition(abs(stackBoard.physicalThickness - 0.8) < 0.000001)
    let declared = stack.replacingOccurrences(of: "(kicad_pcb ", with: "(kicad_pcb (general (thickness 1.2)) ")
    let declaredBoard = try Board(url, Form.parse(Data(declared.utf8)))
    precondition(declaredBoard.physicalThickness == 1.2 && declaredBoard.thicknessSource == "KiCad")
    let incomplete = stack.replacingOccurrences(
        of: #"(layer "dielectric 2" (thickness 0.22) (thickness 0.30))"#, with: "")
    let partial = try Board(url, Form.parse(Data(incomplete.utf8)))
    precondition(partial.physicalThickness == 0.8 && partial.layerDepths.isEmpty && partial.stackThickness == nil)
    var closed = ArtworkView(board: stackBoard, pose: Pose(tilt: 1), options: ViewOptions(), frame: frame)
    precondition(abs(closed.projection.z("In1.Cu") - 0.27) < 0.000001)
    precondition(abs(closed.projection.z("B.Cu") + 0.4) < 0.000001)
    closed.options.thicknessOverride = 1.6
    precondition(abs(closed.projection.span - 1.6) < 0.000001)
    closed.pose.gap = 0.1
    precondition(abs(closed.projection.span - 3.6) < 0.000001)
    closed.pose.gap = -1
    precondition(closed.projection.span == 1.6)
    closed.options.thicknessOverride = nil
    precondition(abs(closed.projection.span - 0.8) < 0.000001)
    print("Verified physical stack, nonuniform dielectrics, minimum, override, reset and fallback.")
    var pose = Pose(yaw: 0.43, tilt: 0.7, gap: 0.29, flipped: true)
    let view = ArtworkView(board: b, pose: pose, options: ViewOptions(), frame: frame)
    let point = b.pads[0].p.applying(view.projection.transform(view.projection.z("B.Cu")))
    precondition(view.hit(point)?.target == .part("R1"))
    pose.magnify(2.5, at: point, center: frame.center)
    var zoom = view
    zoom.pose = pose
    let projected = b.pads[0].p.applying(zoom.projection.transform(zoom.projection.z("B.Cu")))
    precondition((point - projected).length < 0.0001)
    var orbit = Pose(gap: 0.4)
    let c = frame.center
    let a = Projection(b.bounds, in: frame, orbit, layers: b.layers)
    orbit.drag(from: c, to: c + CGPoint(35, 20), in: frame, rotating: true, space: false)
    let rotated = Projection(b.bounds, in: frame, orbit, layers: b.layers)
    precondition(rotated.normal.x > 0 && rotated.normal.y > 0 && a.scale == rotated.scale)
    let held = orbit.rotation
    orbit.drag(from: c, to: c + CGPoint(35, 20), in: frame, rotating: true, space: true)
    precondition(orbit.pan == CGPoint(35, 20) && orbit.rotation == held)
    // A single continuous drag can travel through an edge-on view and beyond it.
    var free = Pose(gap: 0.4)
    free.orbit(from: c, to: c + CGPoint(0, 410), in: frame)
    precondition(free.flipped)
    free.orbit(from: c + CGPoint(0, 410), to: c, in: frame)
    precondition(abs(1 - free.facing) < 0.000001)
    for _ in 0..<4 {
        for _ in 0..<18 { free.nudge(dx: Double.pi / 18, dy: 0) }
        precondition(free.flipped)
        for _ in 0..<18 { free.nudge(dx: Double.pi / 18, dy: 0) }
        precondition(abs(1 - free.facing) < 0.000001)
    }
    precondition(b.parts[0].extrusion < 0)
    var bodies = ViewOptions()
    bodies.bodies = true
    for flipped in [true, false] {
        let test = Pose(tilt: 1.1, gap: 0.4, flipped: flipped)
        let projection = Projection(b.bounds, in: frame, test, layers: b.layers)
        let drawing = BoardDrawing(board: b, camera: projection, options: bodies)
        let bottom = projection.z("B.Cu")
        let mesh = drawing.meshes(b.parts[0], at: bottom)[0]
        let outward = mesh.cap[0] - mesh.base[0]
        let separation =
            b.bounds.center.applying(projection.transform(bottom))
            - b.bounds.center.applying(projection.transform(projection.z("F.Cu")))
        precondition(separation.x * outward.x + separation.y * outward.y > 0)
        precondition(drawing.hit(CGRect.enclosing(mesh.cap).center)?.target == .part("R1"))
    }
    let edge = ArtworkView(board: b, pose: Pose(tilt: .pi / 2, gap: 0.4), options: bodies, frame: frame)
    precondition(edge.projection.edgeOn)
    _ = try Artwork.bitmap(frame.size, paint: edge.draw)
    precondition(PackageHeight.fromBOM([2, 4, 3], body: c.box(4, 2))?.mm == 3)
    precondition(PackageHeight.fromBOM([3, 4, 2], body: c.box(4, 2)) == nil)
    print(
        "Passed drag direction, unrestricted orbit, stable scale, Space pan, underside geometry and edge-on rendering.")
    let folder = URL(fileURLWithPath: ".build/Check-\(UUID())")
    let sub = folder.appendingPathComponent("level")
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let pcb = folder.appendingPathComponent("Main.kicad_pcb")
    try Data(source.utf8).write(to: pcb)
    try Data(#"(kicad_sch (sheet (at 2 2) (size 20 20) (property "Sheetfile" "level/S.kicad_sch")))"#.utf8)
        .write(to: folder.appendingPathComponent("Main.kicad_sch"))
    try Data(wires.utf8).write(to: sub.appendingPathComponent("S.kicad_sch"))
    let p = try Project.load(pcb)
    precondition(p.boards.count == 1 && p.pages(0).count == 2)
    let check = try Data(contentsOf: pcb)
    precondition(check == Data(source.utf8))
    let pdf = try Artwork.pdf(frame.size, paint: view.draw)
    precondition(CGDataProvider(data: pdf as CFData).flatMap(CGPDFDocument.init)?.numberOfPages == 1)
    let png = try Artwork.bitmap(frame.size, paint: view.draw)
    precondition(
        CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }?.width
            == 768)
    print(
        "Passed parser, geometry, nested discovery, crossing, junction, hit testing, zoom anchor, PDF and PNG checks.")
}

// Optional reference data can be supplied alongside an integration project.
// This is test-only. No CSV or private project data goes into the executable.
func compare(_ project: Project, _ b: Board) throws {
    func table(_ path: URL) throws -> [[String]] {
        let text = try String(contentsOf: path, encoding: .utf8)
        return text.split(whereSeparator: \.isNewline).dropFirst().map { $0.components(separatedBy: ",") }
    }
    let netsURL = project.source.appendingPathComponent("Nets.csv")
    guard FileManager.default.fileExists(atPath: netsURL.path) else { return }
    let rows = try table(netsURL)
    guard rows.first?.count == 3 else { return }
    var pins = 0
    for row in rows {
        let name = row[0]
        let expected = Set(row[2].components(separatedBy: " "))
        let actual = Set(b.pads.filter { $0.net == name }.map { "\($0.ref).\($0.number)" })
        let related = Set(
            project.sheets.flatMap { s in
                s.symbols.flatMap { part in part.pins.filter { $0.net == name }.map { "\(part.ref).\($0.number)" } }
            })
        guard actual == expected && expected == related else {
            throw ReadError(
                "Net \(name) mismatch. Board \(actual.symmetricDifference(expected)), sheets \(related.symmetricDifference(expected))"
            )
        }
        pins += expected.count
    }
    precondition(b.nets.count == rows.count)
    print("Matched \(pins) pins across \(rows.count) nets independently against the reference table on both views.")
    let placements = b.url.parent.appendingPathComponent("Assembly-all.csv")
    guard FileManager.default.fileExists(atPath: placements.path) else { return }
    let positions = try table(placements)
    var checked = 0
    for row in positions where row.count >= 10 {
        guard let part = b.parts.first(where: { $0.ref == row[0] }), let x = Double(row[8]), let y = Double(row[9]),
            let pin = part.pads.first(where: { $0.number == row[7] })
        else { continue }
        let pos = CGPoint(pin.p.x - b.bounds.minX, b.bounds.maxY - pin.p.y)
        guard (CGPoint(x, y) - pos).length <= 0.0051 else {
            throw ReadError("Orientation error \(part.ref), \(pos), expected \(x),\(y)")
        }
        checked += 1
    }
    print("Verified reference pad positions for \(checked) placements.")
}

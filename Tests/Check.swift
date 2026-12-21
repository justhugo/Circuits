import AppKit

@main
struct Checks {
    @MainActor static func main() throws {
        try standardsTests()
        guard let path = CommandLine.arguments.dropFirst().first else { return }
        let project = try Project.load(URL(fileURLWithPath: path))
        print("Found", project.boards.count, "boards,", project.sheets.count, "sheets.", project.issues)
        for b in project.boards {
            print(
                b.url.stem, b.bounds, b.layers, b.parts.count, "parts", b.tracks.count, "tracks", b.vias.count, "vias",
                b.nets.count, "nets", b.issues)
        }
        for i in project.sheetOrder {
            let s = project.sheets[i]
            print(
                i, s.url.stem, s.bounds, s.symbols.count, "parts", s.nets.count, "nets",
                s.wires.filter { $0.net.isEmpty }.count, "unnamed wires", s.issues.count, "issues")
        }
        guard let b = project.boards.first else { return }
        try compare(project, b)
        for (j, board) in project.boards.enumerated() {
            let studio = Studio()
            studio.install(project)
            studio.chooseBoard(j)
            studio.browse(.nets)
            let names = studio.matches.map(\.target)
            precondition(names.count == board.nets.count)
            let initial = studio.pcbLens.pose
            for name in names {
                studio.stepCatalog(1)
                precondition(studio.catalog == .nets && studio.selection == name && studio.pcbLens.pose == initial)
            }
            if names.count > 1 {
                studio.stepCatalog(-1)
                precondition(studio.selection == names[names.count - 2])
                studio.query = names[0].name
                studio.select(names[0])
                precondition(studio.matches.first?.target == names[0] && studio.query == names[0].name)
                studio.query = names[0].name.displayName
                precondition(studio.matches.first?.target == names[0])
            }
            studio.browse(.parts)
            studio.stepCatalog(1)
            precondition(studio.catalog == .parts)
            studio.dismissSearch()
            precondition(studio.catalog == nil)
            print(
                "Verified", names.count, "net selections for", board.url.stem, "and heights",
                board.parts.compactMap(\.declaredHeight).prefix(3))
        }
        let output = URL(fileURLWithPath: ".build")
        let rect = CGRect(x: 0, y: 0, width: 1140, height: 780)
        var view = ArtworkView(board: b, pose: Pose(), options: ViewOptions(), frame: rect)
        func render(_ name: String) throws {
            try Artwork.bitmap(rect.size, paint: view.draw).write(to: output.appendingPathComponent(name + ".png"))
        }
        try render("board")
        view.options.bodies = true
        try render("body")
        view.options.bodies = false
        view.pose = Pose(yaw: -0.38, tilt: 1.04, gap: 0.63)
        try render("stack")
        view.options.bodies = true
        try render("assembly")
        view.pose = Pose(yaw: -0.38, tilt: 1.18, gap: 0.63, flipped: true)
        try render("underside")
        view.pose = Pose(yaw: -0.38, tilt: 1.04, gap: 0.63)
        view.options.bodies = false
        view.options.selection = .net("3V3")
        try render("trace")
        for (i, board) in project.boards.enumerated() {
            view = ArtworkView(
                board: board, pose: Pose(yaw: -0.38, tilt: 1.04, gap: 0.63), options: ViewOptions(), frame: rect)
            try render("demo\(i)")
        }
        for (i, s) in project.sheets.enumerated() {
            view = ArtworkView(sheet: s, pose: Pose(), options: ViewOptions(), frame: rect)
            try render("sheet\(i)")
        }
        if let page = project.pages(project.firstBoard).first(where: { !project.sheets[$0].symbols.isEmpty }),
            let ref = project.sheets[page].symbols.first(where: { sym in b.parts.contains { $0.ref == sym.ref } })?.ref
        {
            let studio = Studio()
            studio.install(project)
            studio.chooseSheet(page)
            studio.mode = .both
            studio.options.mapSheet = false
            studio.preview(.part(ref))
            for pcb in [true, false] {
                var v = ArtworkView(
                    board: pcb ? b : nil, sheet: pcb ? nil : studio.sheet, pose: Pose(),
                    options: studio.renderedOptions(board: pcb), frame: rect)
                precondition(v.options.hover == .part(ref))
                let lit = try Artwork.bitmap(rect.size, paint: v.draw)
                v.options.hover = nil
                let plain = try Artwork.bitmap(rect.size, paint: v.draw)
                precondition(plain != lit)
            }
            studio.preview(nil)
            studio.step(1)
            precondition(studio.options.hidden.count == b.layers.count - 1)
            studio.isolate(nil)
            studio.select(.part(ref))
            precondition(studio.sheet?.contains(.part(ref)) == true)
            studio.clear()
            precondition(studio.selection == nil)
            print("Verified linked hover rendering, selection, layer isolation and clear.")
        }
        let pdf = try Artwork.pdf(rect.size, paint: view.draw)
        precondition(pdf.starts(with: Data("%PDF".utf8)))
    }
}

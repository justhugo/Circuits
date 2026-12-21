import Foundation

struct Project {
    let source: URL
    var boards = [Board]()
    var sheets = [Sheet]()
    var issues = [String]()
    var firstBoard: Int?
    var firstSheet: Int?
    var boardBySheet = [Int: Int]()
    var sheetOrder = [Int]()
    var sheetDepth = [Int: Int]()
    var children = [Int: [String: Int]]()

    func pages(_ board: Int?) -> [Int] { sheetOrder.filter { boardBySheet[$0] == board } }
    func group(_ page: Int) -> Set<String> {
        var refs = Set<String>()
        var queue = [page]
        var seen = Set<Int>()
        while let i = queue.popLast() {
            guard seen.insert(i).inserted else { continue }
            refs.formUnion(sheets[i].refs)
            if let links = children[i] { queue += links.values }
        }
        return refs
    }
    static func load(_ input: URL) throws -> Project {
        let fm = FileManager.default
        let url = input.standardizedFileURL.resolvingSymlinksInPath()
        let directory = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        let base = directory ? url : url.parent
        let extensions = ["kicad_pcb", "kicad_sch", "kicad_pro"]
        guard directory || extensions.contains(url.pathExtension.lowercased()) else {
            throw ReadError("Choose a .kicad_pcb, .kicad_sch, .kicad_pro or a folder containing them.")
        }
        var files = [URL]()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey]
        var flags: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
        if !directory { flags.insert(.skipsSubdirectoryDescendants) }
        if let it = fm.enumerator(at: base, includingPropertiesForKeys: Array(keys), options: flags) {
            for case let path as URL in it {
                try Task.checkCancellation()
                let info = try? path.resourceValues(forKeys: keys)
                if info?.isDirectory == true {
                    if path.lastPathComponent.hasSuffix("-backups") || path.pathExtension == "pretty" {
                        it.skipDescendants()
                    }
                    continue
                }
                if info?.isRegularFile == true && info?.isSymbolicLink != true && !path.lastPathComponent.hasPrefix("~")
                    && ["kicad_pcb", "kicad_sch"].contains(path.pathExtension.lowercased())
                {
                    files.append(path.standardizedFileURL)
                }
            }
        }
        if !directory && url.pathExtension != "kicad_pro" && !files.contains(url) { files.append(url) }
        guard !files.isEmpty else {
            throw ReadError("No KiCad boards or schematics found in \(base.lastPathComponent).")
        }
        let rootBOM =
            directory && files.filter({ $0.pathExtension.lowercased() == "kicad_pcb" }).count == 1
            ? PackageHeight.dimensions(in: base) : [:]
        var result = Project(source: url)
        var visited = Set<String>()
        var todo = files.sorted { $1.path.before($0.path) }
        while let file = todo.popLast() {
            try Task.checkCancellation()
            guard visited.insert(file.path).inserted else { continue }
            do {
                let root = try Form.read(file)
                if file.pathExtension.lowercased() == "kicad_pcb" {
                    result.boards.append(
                        try Board(
                            file, root,
                            bom: rootBOM.isEmpty && directory ? PackageHeight.dimensions(in: file.parent) : rootBOM))
                } else {
                    let sheet = try Sheet(file, root)
                    result.sheets.append(sheet)
                    for link in sheet.links where !link.file.isEmpty {
                        let dst = file.parent.appendingPathComponent(link.file).standardizedFileURL
                            .resolvingSymlinksInPath()
                        if dst.path.hasPrefix(base.path + "/"), dst.pathExtension.lowercased() == "kicad_sch",
                            (try? dst.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                        {
                            todo.append(dst)
                        }
                    }
                }
            } catch {
                if !directory && file.path == url.path { throw error }
                result.issues.append("\(file.lastPathComponent) — \(error.localizedDescription)")
            }
        }
        guard !result.boards.isEmpty || !result.sheets.isEmpty else {
            throw ReadError(result.issues.first ?? "No readable KiCad documents.")
        }
        let names = Dictionary(grouping: result.sheets, by: { $0.pageName })
        for i in result.sheets.indices where (names[result.sheets[i].pageName]?.count ?? 0) > 1 {
            result.sheets[i].pageName = result.sheets[i].url.stem
        }
        let sheets = result.sheets
        let boards = result.boards
        var childIndices = Set<Int>()
        for (i, s) in sheets.enumerated() {
            for link in s.links {
                let path = s.url.parent.appendingPathComponent(link.file).standardizedFileURL.resolvingSymlinksInPath()
                if let j = sheets.firstIndex(where: { $0.url.path == path.path }) {
                    result.children[i, default: [:]][link.file] = j
                    childIndices.insert(j)
                } else {
                    result.issues.append("Could not resolve \(link.file) from \(s.url.lastPathComponent).")
                }
            }
        }
        var seen = Set<Int>()
        func visit(_ i: Int, board: Int?, depth: Int) {
            guard depth < 100, seen.insert(i).inserted else { return }
            result.sheetOrder.append(i)
            result.sheetDepth[i] = depth
            result.boardBySheet[i] = board
            result.sheets[i].connect(to: board.map { boards[$0] })
            for link in sheets[i].links {
                if let child = result.children[i]?[link.file] { visit(child, board: board, depth: depth + 1) }
            }
        }
        for i in sheets.indices.filter({ !childIndices.contains($0) }) + Array(sheets.indices) where !seen.contains(i) {
            let s = sheets[i].url
            let candidates = boards.indices.filter { boards[$0].url.parent.path == s.parent.path }
            let match =
                candidates.first { boards[$0].url.stem == s.stem } ?? (candidates.count == 1 ? candidates.first : nil)
            visit(i, board: match, depth: 0)
        }
        let preferred = !directory ? sheets.firstIndex { $0.url.stem == url.stem } : nil
        result.firstBoard =
            preferred.flatMap { result.boardBySheet[$0] } ?? boards.firstIndex { $0.url.stem == url.stem }
            ?? boards.indices.first
        result.firstSheet =
            preferred ?? result.pages(result.firstBoard).first ?? (boards.isEmpty ? result.sheetOrder.first : nil)
        if let preferred, url.pathExtension.lowercased() == "kicad_sch" {
            result.firstBoard = result.boardBySheet[preferred]
        }
        return result
    }
}

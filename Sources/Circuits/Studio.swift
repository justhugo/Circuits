import SwiftUI
import UniformTypeIdentifiers

enum Mode: String, CaseIterable {
    case board = "Board"
    case sheet = "Schematic"
    case both = "Both"
    var icon: String {
        switch self {
        case .board: return "cpu"
        case .sheet: return "point.3.connected.trianglepath.dotted"
        case .both: return "rectangle.split.2x1"
        }
    }
}

@MainActor
final class Lens: ObservableObject {
    weak var surface: Surface?
    @Published var pose = Pose() { didSet { revision &+= 1 } }
    private(set) var revision = 0
    func move(_ dest: Pose, animated: Bool = true) {
        pose = dest
        surface?.move(dest, animated: animated)
    }
    func fit() {
        var p = pose
        p.zoom = 1
        p.pan = .zero
        p.fitRotation = nil
        move(p)
    }
    func zoom(_ f: CGFloat) {
        var p = pose
        p.zoom = min(120, max(0.15, p.zoom * f))
        p.pan = p.pan * (p.zoom / pose.zoom)
        move(p)
    }
    func stack(_ on: Bool) {
        move(on ? Pose(yaw: -0.38, tilt: 1.04, gap: 0.63, flipped: pose.flipped) : Pose(flipped: pose.flipped))
    }
    func space(_ gap: CGFloat) {
        var p = pose
        p.gap = gap
        move(p, animated: false)
    }
}

enum Catalog: String, CaseIterable {
    case parts = "Parts"
    case nets = "Nets"
}

struct Match: Identifiable {
    let target: Selection
    var description: String
    var id: Selection { target }
}

@MainActor
final class Studio: NSObject, ObservableObject, NSOpenSavePanelDelegate {
    @Published var project: Project?
    @Published var mode = Mode.board
    @Published var boardID: Int?
    @Published var sheetID: Int?
    @Published var options = ViewOptions()
    @Published var loading: String?
    @Published var problem: String?
    @Published var showInspector = false
    @Published private(set) var preview: Selection?
    func preview(_ item: Selection?) {
        if preview != item { preview = item }
    }
    @Published var sidebar: NavigationSplitViewVisibility = .all
    @Published var query = ""
    @Published var catalog: Catalog?
    @Published var focusSearch = 0
    @Published var help = false
    @Published var recents = UserDefaults.standard.stringArray(forKey: "Opened") ?? []
    @Published var appeared = false
    @Published var index = [Match]()
    var reading: Task<Project, Error>?
    var loadID = UUID()
    let pcbLens = Lens(), paperLens = Lens()
    var lastBoard = true
    var lens: Lens { mode == .board || (mode == .both && lastBoard) ? pcbLens : paperLens }
    var board: Board? { boardID.flatMap { project?.boards[$0] } }
    var sheet: Sheet? { sheetID.flatMap { project?.sheets[$0] } }
    var pages: [Int] { project?.pages(boardID) ?? [] }
    var selection: Selection? { options.selection }
    var title: String { board?.url.stem ?? sheet?.url.stem ?? "Circuits" }
    var matches: [Match] {
        let text = query.trimmed
        let candidates: [Match]
        if catalog == .nets, let board {
            candidates = board.nets.map { Match(target: .net($0), description: "Net") }
        } else if catalog == .parts, let board {
            let refs = Set(board.parts.map(\.ref))
            candidates = index.filter { $0.target.isPart && refs.contains($0.target.name) }
        } else {
            candidates = index.filter { catalog == nil || $0.target.isPart == (catalog == .parts) }
        }
        if text.isEmpty { return candidates }
        let results = candidates.filter {
            $0.target.name.displayName.localizedCaseInsensitiveContains(text)
                || $0.target.name.localizedCaseInsensitiveContains(text)
                || ($0.target.isPart && $0.description.localizedCaseInsensitiveContains(text))
        }
        func exact(_ match: Match) -> Bool {
            let name = match.target.name
            return name.caseInsensitiveCompare(text) == .orderedSame
                || name.displayName.caseInsensitiveCompare(text) == .orderedSame
        }
        return results.filter(exact) + results.filter { !exact($0) }
    }
    var inspectionIssues: [String] {
        (project?.issues ?? []) + (board?.issues ?? []) + (sheet?.issues ?? [])
    }
    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        if url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return true
        }
        return ["kicad_pcb", "kicad_sch", "kicad_pro"].contains(url.pathExtension.lowercased())
    }
    func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        panel.message = "Choose a KiCad board, schematic, project or folder."
        panel.delegate = self
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }
    func open(_ path: URL, recent: Bool = false) {
        guard path.isFileURL else { return }
        var selected = path
        let defaults = UserDefaults.standard
        let key = "RecentBookmarks"
        let saved = defaults.dictionary(forKey: key) as? [String: Data] ?? [:]
        if recent, let bookmark = saved[path.path] {
            var stale = false
            do {
                selected = try URL(
                    resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil,
                    bookmarkDataIsStale: &stale)
            } catch {
                problem = "Please use File → Open to grant access to \(path.lastPathComponent) again."
                return
            }
        }
        let scoped = selected.startAccessingSecurityScopedResource()
        let source = selected
        if source.pathExtension.lowercased() == "kicad_pro",
            (try? FileManager.default.contentsOfDirectory(atPath: source.parent.path)) == nil
        {
            if scoped { source.stopAccessingSecurityScopedResource() }
            let panel = NSOpenPanel()
            panel.directoryURL = source.parent
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.message = "Open the project folder to read the board and its linked schematics."
            panel.prompt = "Open Folder"
            if panel.runModal() == .OK, let folder = panel.url { open(folder) }
            return
        }
        loading = path.lastPathComponent
        problem = nil
        reading?.cancel()
        let identity = UUID()
        loadID = identity
        let task = Task.detached(priority: .userInitiated) { try Project.load(source) }
        reading = task
        Task {
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            let result = await task.result
            guard identity == loadID else { return }
            loading = nil
            reading = nil
            switch result {
            case .success(let value):
                install(value)
                recents.removeAll { $0 == path.path || $0 == source.path }
                recents.insert(source.path, at: 0)
                recents = Array(recents.prefix(10))
                defaults.set(recents, forKey: "Opened")
                #if SANDBOXED
                    var bookmarks = saved
                    if let data = try? source.bookmarkData(
                        options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                        includingResourceValuesForKeys: nil, relativeTo: nil)
                    {
                        bookmarks[source.path] = data
                    }
                    defaults.set(bookmarks.filter { recents.contains($0.key) }, forKey: key)
                #endif
                NSDocumentController.shared.noteNewRecentDocumentURL(source)
            case .failure(let error):
                if !(error is CancellationError) { problem = error.localizedDescription }
            }
        }
    }
    func install(_ p: Project) {
        preview(nil)
        project = p
        boardID = p.firstBoard
        sheetID = p.firstSheet
        query = ""
        catalog = nil
        showInspector = false
        options = ViewOptions()
        mode = p.source.pathExtension.lowercased() == "kicad_sch" || boardID == nil ? .sheet : .board
        pcbLens.move(Pose(), animated: false)
        paperLens.move(Pose(), animated: false)
        reindex()
        if !p.issues.isEmpty { showInspector = true }
    }
    func reindex() {
        var entries = [Match]()
        var seen = Set<String>()
        var nets = Set(board?.nets ?? [])
        for p in board?.parts ?? [] where seen.insert(p.ref).inserted {
            entries.append(Match(target: .part(p.ref), description: p.value.or(p.footprint)))
        }
        if let project {
            for i in pages {
                let s = project.sheets[i]
                nets.formUnion(s.nets)
                for sym in s.symbols where !sym.ref.hasPrefix("#") && seen.insert(sym.ref).inserted {
                    entries.append(Match(target: .part(sym.ref), description: sym.value))
                }
            }
        }
        entries += nets.sorted { $0.before($1) }.map { Match(target: .net($0), description: "Net") }
        index = entries
    }
    func chooseBoard(_ i: Int) {
        if boardID != i {
            boardID = i
            options = ViewOptions()
            pcbLens.move(Pose(), animated: false)
            setPage(pages.first)
            reindex()
        }
        mode = .board
    }
    func setPage(_ i: Int?) {
        if i != sheetID {
            preview(nil)
            sheetID = i
            paperLens.move(Pose(), animated: false)
        }
    }
    func chooseSheet(_ i: Int) {
        guard let project else { return }
        if boardID != project.boardBySheet[i] {
            boardID = project.boardBySheet[i]
            options = ViewOptions()
            pcbLens.move(Pose(), animated: false)
            reindex()
        }
        setPage(i)
        if let selection, !project.sheets[i].contains(selection) { clear() }
        if mode != .both || board == nil { mode = .sheet }
        lastBoard = false
    }
    func follow(_ file: String) {
        if let sheetID, let j = project?.children[sheetID]?[file] {
            chooseSheet(j)
        } else {
            problem = "Couldn’t find \(file) in this folder. Open the folder that contains the whole project."
        }
    }
    func select(_ target: Selection?, zoom: Bool = false) {
        guard let target else {
            clear()
            return
        }
        if catalog == nil { dismissSearch() }
        preview(nil)
        options.selection = target
        showInspector = true
        if let project {
            if sheet?.contains(target) != true {
                if let i = pages.first(where: { project.sheets[$0].contains(target) }) {
                    setPage(i)
                } else if mode == .sheet && board != nil {
                    mode = .board
                }
            }
            if mode == .board && board?.region(target).isNull == true && sheet?.contains(target) == true {
                mode = .sheet
            }
        }
        if let board {
            if target.isPart, let part = board.parts.first(where: { $0.ref == target.name }) {
                options.hidden.remove(part.layer)
                if (zoom || options.bodies) && !pcbLens.pose.angled && (part.layer == "B.Cu") != pcbLens.pose.flipped {
                    pcbLens.move(Pose(flipped: part.layer == "B.Cu"), animated: false)
                }
            } else if !target.isPart {
                let layers = Set(
                    board.tracks.filter { $0.net == target.name }.map(\.layer)
                        + board.pads.filter { $0.net == target.name }.flatMap(\.layers))
                if layers.isSubset(of: options.hidden) { options.hidden.subtract(layers) }
            }
        }
        if zoom { focus() }
        focusCanvas()
        if NSWorkspace.shared.isVoiceOverEnabled, let window = lens.surface?.window {
            NSAccessibility.post(
                element: window, notification: .announcementRequested,
                userInfo: [
                    .announcement: summary(pcb: mode != .sheet),
                    .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                ])
        }
    }
    func summary(pcb: Bool) -> String {
        func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
        if let sel = selection {
            if sel.isPart, let p = board?.parts.first(where: { $0.ref == sel.name }) {
                return "\(p.ref), \(p.value), \(layerTitle(p.layer)), \(p.pads.count) pads, \(p.nets.count) nets"
            } else if !sel.isPart, let b = board {
                let pads = b.pads.filter { $0.net == sel.name }
                let parts = Set(pads.map(\.ref)).count
                let vias = b.vias.filter { $0.net == sel.name }.count
                return
                    "Net \(sel.name.displayName), \(count(pads.count,"pad")) on \(count(parts,"part")), \(count(vias,"via"))"
            }
            return sel.name
        }
        if pcb, let b = board {
            let visible = b.layers.filter { !options.hidden.contains($0) }.map(layerTitle).joined(separator: ", ")
            return "\(title), \(b.parts.count) parts, \(b.nets.count) nets. Visible layers include \(visible)."
        }
        guard let sheet else { return "" }
        return "\(sheet.pageName), \(sheet.symbols.count) symbols, \(sheet.nets.count) nets"
    }
    func browse(_ category: Catalog) {
        sidebar = .all
        query = ""
        catalog = category
        focusCanvas()
    }
    func stepCatalog(_ increment: Int) {
        guard catalog != nil else { return }
        let rows = matches
        guard !rows.isEmpty else { return }
        let i = rows.firstIndex { $0.target == selection } ?? (increment > 0 ? -1 : rows.count)
        let row = rows[max(0, min(rows.count - 1, i + increment))]
        if row.target != selection { select(row.target) }
    }
    private func focusCanvas() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let canvas = self.lens.surface ?? self.pcbLens.surface ?? self.paperLens.surface else {
                return
            }
            canvas.window?.makeFirstResponder(canvas)
        }
    }
    func focus() {
        guard let selection else { return }
        let boardRevision = pcbLens.revision
        let paperRevision = paperLens.revision
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.selection == selection else { return }
            if self.pcbLens.revision == boardRevision, let board = self.board, self.mode != .sheet,
                let view = self.pcbLens.surface
            {
                let layer = selection.isPart ? board.parts.first { $0.ref == selection.name }?.layer : nil
                let p = view.art.projection.focus(
                    board.region(selection), layer: layer, includeStack: !selection.isPart)
                self.pcbLens.move(p)
            }
            if self.paperLens.revision == paperRevision, let sheet = self.sheet, self.mode != .board,
                let view = self.paperLens.surface
            {
                self.paperLens.move(view.art.projection.focus(sheet.region(selection), layer: nil))
            }
        }
    }
    func clear() {
        preview(nil)
        if selection != nil {
            options.selection = nil
            showInspector = false
        }
    }
    func isolate(_ layer: String?) {
        guard let board else { return }
        options.hidden = Set(board.layers.filter { layer != nil && $0 != layer })
        if mode == .sheet { mode = .board }
    }
    func step(_ amount: Int) {
        if mode == .sheet {
            let ids = pages
            guard !ids.isEmpty else { return }
            let current = sheetID.flatMap { ids.firstIndex(of: $0) } ?? 0
            chooseSheet(ids[(current + amount + ids.count) % ids.count])
        } else if let board, !board.layers.isEmpty {
            let ls = board.layers
            let visible = ls.indices.filter { !options.hidden.contains(ls[$0]) }
            let i = visible.count == 1 ? visible[0] : (amount == 1 ? -1 : ls.count)
            isolate(ls[(i + amount + ls.count) % ls.count])
        }
    }
    func top(_ back: Bool = false) {
        if mode == .sheet { mode = .board }
        isolate(nil)
        pcbLens.move(Pose(flipped: back))
    }
    func stack() {
        if mode == .sheet { mode = .board }
        if !pcbLens.pose.angled { isolate(nil) }
        pcbLens.stack(!pcbLens.pose.angled)
    }
    func search() {
        catalog = nil
        sidebar = .all
        focusSearch += 1
    }
    func dismissSearch() {
        query = ""
        catalog = nil
    }
    func renderedOptions(board: Bool) -> ViewOptions {
        var result = options
        result.contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if result.contrast { result.grid = false }
        result.hover = preview
        if board && mode == .both && selection == nil && options.mapSheet, let sheetID, let project {
            let refs = project.group(sheetID)
            if refs.count < (self.board?.parts.count ?? 0) { result.sheetsParts = refs }
        }
        return result
    }
    func export(_ type: UTType, copy: Bool = false) {
        var views = [ArtworkView]()
        if mode != .sheet, var b = pcbLens.surface?.art {
            b.options.hover = nil
            views.append(b)
        }
        if mode != .board, var s = paperLens.surface?.art {
            s.options.hover = nil
            views.append(s)
        }
        guard !views.isEmpty else { return }
        let size = CGSize(width: views.reduce(0) { $0 + $1.frame.width }, height: views.map(\.frame.height).max() ?? 0)
        func paint(_ c: CGContext) {
            for view in views {
                view.draw(c)
                c.translateBy(x: view.frame.width, y: 0)
            }
        }
        do {
            let data = try type == .pdf ? Artwork.pdf(size, paint: paint) : Artwork.bitmap(size, scale: 2, paint: paint)
            if copy {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setData(data, forType: .png)
            } else {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [type]
                panel.nameFieldStringValue = "\(title) – \(mode.rawValue).\(type == .pdf ? "pdf" : "png")"
                if panel.runModal() == .OK, let url = panel.url { try data.write(to: url, options: .atomic) }
            }
        } catch { problem = error.localizedDescription }
    }
}

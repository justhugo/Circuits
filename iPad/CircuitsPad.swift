import SwiftUI
import UIKit
import UniformTypeIdentifiers

@main struct CircuitsPad: App {
    var body: some Scene {
        WindowGroup { PadWorkspace() }
    }
}

private enum Panel: String, CaseIterable {
    case board = "Board"
    case schematic = "Schematic"
    case both = "Both"
}

@MainActor private final class ReaderSession: ObservableObject {
    @Published var project: Project?
    @Published var boardID: Int?
    @Published var sheetID: Int?
    @Published var panel = Panel.board
    @Published var view = ViewOptions()
    @Published var boardPose = Pose()
    @Published var sheetPose = Pose()
    @Published var loading = false
    @Published var error: String?
    @Published var category = 0
    @Published var filter = ""
    private var loadTask: Task<Void, Never>?
    var board: Board? { boardID.flatMap { project?.boards[$0] } }
    var sheet: Sheet? { sheetID.flatMap { project?.sheets[$0] } }
    var pages: [Int] { project?.pages(boardID) ?? [] }

    func open(_ url: URL) {
        guard url.isFileURL else { return }
        loading = true
        loadTask?.cancel()
        loadTask = Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let value = try await Task.detached(priority: .userInitiated) { try Project.load(url) }.value
                guard !Task.isCancelled else { return }
                project = value
                filter = ""
                category = 0
                boardID = value.firstBoard
                sheetID = value.firstSheet
                panel = boardID == nil || url.pathExtension.lowercased() == "kicad_sch" ? .schematic : .board
                view = ViewOptions()
                boardPose = Pose()
                sheetPose = Pose()
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
    func showBoard(_ i: Int) {
        if i != boardID {
            boardID = i
            sheetID = pages.first
            view = ViewOptions()
            boardPose = Pose()
            sheetPose = Pose()
        }
        panel = .board
    }
    func showSheet(_ i: Int) {
        if boardID != project?.boardBySheet[i] {
            boardID = project?.boardBySheet[i]
            view = ViewOptions()
            boardPose = Pose()
        }
        sheetID = i
        sheetPose = Pose()
        if panel != .both || boardID == nil { panel = .schematic }
        if let sel = view.selection, sheet?.contains(sel) != true { view.selection = nil }
    }
    func choose(_ target: Selection?) {
        view.selection = target
        guard let target else { return }
        if sheet?.contains(target) != true, let i = pages.first(where: { project?.sheets[$0].contains(target) == true })
        {
            sheetID = i
            sheetPose = Pose()
        }
        if target.isPart, let part = board?.parts.first(where: { $0.ref == target.name }) {
            view.hidden.remove(part.layer)
            if view.bodies && !boardPose.angled && boardPose.flipped != (part.layer == "B.Cu") {
                boardPose = Pose(flipped: part.layer == "B.Cu")
            }
        }
        if panel == .schematic && sheet?.contains(target) != true && board != nil { panel = .board }
        if panel == .board && board?.region(target).isNull == true && sheet?.contains(target) == true {
            panel = .schematic
        }
    }
    func pick(_ hit: Hit?) {
        if let file = hit?.link, let id = sheetID, let next = project?.children[id]?[file] {
            showSheet(next)
        } else {
            choose(hit?.target)
        }
    }
    func fit() {
        boardPose.zoom = 1
        boardPose.pan = .zero
        boardPose.fitRotation = nil
        sheetPose = Pose()
    }
    func stack() {
        view.hidden.removeAll()
        let back = boardPose.flipped
        boardPose = boardPose.angled ? Pose(flipped: back) : Pose(yaw: -0.38, tilt: 1.04, gap: 0.63, flipped: back)
    }
    var choices: [Selection] {
        var nets = Set(board?.nets ?? [])
        var refs = Set((board?.parts ?? []).map(\.ref))
        if board == nil {
            for i in pages {
                if let page = project?.sheets[i] {
                    nets.formUnion(page.nets)
                    refs.formUnion(page.refs)
                }
            }
        }
        let text = filter.trimmed
        return (category == 1 ? nets : refs).filter {
            text.isEmpty || $0.displayName.localizedCaseInsensitiveContains(text)
                || $0.localizedCaseInsensitiveContains(text)
        }
        .sorted { $0.before($1) }.map { category == 1 ? Selection.net($0) : Selection.part($0) }
    }
    var summary: String {
        if let target = view.selection {
            if let b = board {
                if target.isPart, let part = b.parts.first(where: { $0.ref == target.name }) {
                    return "\(part.ref) · \(part.value) · \(layerTitle(part.layer)) · \(part.pads.count) pads"
                }
                if !target.isPart {
                    return "\(target.name.displayName) · \(b.pads.filter{$0.net == target.name}.count) pads"
                }
            }
            return target.name
        }
        if let board, panel != .schematic { return "\(board.parts.count) parts · \(board.nets.count) nets" }
        return sheet?.pageName ?? "Circuits"
    }
}

private typealias StateValue<T> = SwiftUI.State<T>
private struct PadWorkspace: View {
    @StateObject private var s = ReaderSession()
    @StateValue private var picker = false
    @StateValue private var folder = true
    @StateValue private var visibility = NavigationSplitViewVisibility.all
    @StateValue private var privacy = false
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Group {
            if let p = s.project {
                NavigationSplitView(columnVisibility: $visibility) {
                    VStack(spacing: 0) {
                        Picker("Browse", selection: $s.category) {
                            Text("Project").tag(0)
                            Text("Nets").tag(1)
                            Text("Parts").tag(2)
                        }.pickerStyle(.segmented).padding()
                        if s.category == 0 {
                            sidebar(p)
                        } else {
                            TextField("Filter", text: $s.filter).textFieldStyle(.roundedBorder).padding(.horizontal)
                            List(s.choices, id: \.self) { sel in
                                Button {
                                    s.choose(sel)
                                } label: {
                                    HStack {
                                        Text(sel.name.displayName).monospaced()
                                        Spacer()
                                        if sel == s.view.selection { Image(systemName: "checkmark") }
                                    }
                                }.accessibilityAddTraits(sel == s.view.selection ? .isSelected : [])
                            }
                        }
                    }
                    .navigationTitle("Circuits")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                openActions
                                Button("Privacy") { privacy = true }
                            } label: {
                                Label("Open", systemImage: "folder")
                            }
                        }
                    }
                } detail: {
                    detail
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "square.3.layers.3d").font(.system(size: 62)).foregroundStyle(.teal)
                        .accessibilityHidden(true)
                    Text("Circuits").font(.largeTitle.bold())
                    Text("Choose a folder to explore its boards and linked schematics.").multilineTextAlignment(.center)
                    HStack { openActions }.buttonStyle(.borderedProminent).controlSize(.large)
                    Button("Privacy") { privacy = true }
                }.padding()
            }
        }
        .overlay {
            if s.loading {
                ProgressView("Opening…").padding(24).background(
                    .regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .fileImporter(
            isPresented: $picker,
            allowedContentTypes: folder
                ? [.folder] : ["kicad_pcb", "kicad_sch"].compactMap { UTType(filenameExtension: $0) }
        ) { result in
            do { s.open(try result.get()) } catch { s.error = error.localizedDescription }
        }
        .onOpenURL { s.open($0) }
        #if targetEnvironment(simulator)
            .onAppear {
                if s.project == nil, CommandLine.arguments.contains("--open-samples") {
                    s.open(URL.documentsDirectory.appendingPathComponent("Sample projects", isDirectory: true))
                }
            }
        #endif
        .alert("Circuits", isPresented: Binding(get: { s.error != nil }, set: { if !$0 { s.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(s.error ?? "")
        }
        .alert("Privacy", isPresented: $privacy) {
            Button("Privacy Policy") {
                UIApplication.shared.open(URL(string: "https://github.com/justhugo/Circuits/blob/main/PRIVACY.md")!)
            }
            Button("Done") {}
        } message: {
            Text(
                "Circuits reads your chosen files on this device. It sends no project data or analytics. Open a folder to grant access to its linked files."
            )
        }
    }
    @ViewBuilder var openActions: some View {
        Button("Open Folder") {
            folder = true
            picker = true
        }
        Button("Open File") {
            folder = false
            picker = true
        }
    }
    func sidebar(_ p: Project) -> some View {
        List {
            if !p.boards.isEmpty {
                Section("Boards") {
                    ForEach(p.boards.indices, id: \.self) { i in
                        Button {
                            s.showBoard(i)
                        } label: {
                            Label(p.boards[i].url.stem, systemImage: "cpu")
                        }
                        .accessibilityAddTraits(i == s.boardID ? .isSelected : [])
                    }
                }
            }
            if !p.sheets.isEmpty {
                Section("Schematics") {
                    ForEach(p.sheetOrder, id: \.self) { i in
                        Button {
                            s.showSheet(i)
                        } label: {
                            Label(p.sheets[i].pageName, systemImage: "doc").padding(
                                .leading, CGFloat(min(3, p.sheetDepth[i] ?? 0)) * 10)
                        }.accessibilityAddTraits(i == s.sheetID ? .isSelected : [])
                    }
                }
            }
            if let b = s.board, s.panel != .schematic {
                Section("Copper layers") {
                    Button("Show All") { s.view.hidden.removeAll() }
                    ForEach(b.layers, id: \.self) { l in
                        Button {
                            s.view.hidden =
                                s.view.hidden == Set(b.layers.filter { $0 != l })
                                ? [] : Set(b.layers.filter { $0 != l })
                        } label: {
                            Label(layerTitle(l), systemImage: s.view.hidden.contains(l) ? "eye.slash" : "eye")
                        }.accessibilityValue(s.view.hidden.contains(l) ? "Hidden" : "Visible")
                    }
                }
            }
            let notes = p.issues + (s.board?.issues ?? []) + (s.sheet?.issues ?? [])
            if !notes.isEmpty {
                Section("Reading notes") {
                    ForEach(notes.indices, id: \.self) { i in Text(notes[i]).font(.caption) }
                }
            }
        }
    }
    func canvas(_ pcb: Bool) -> some View {
        var options = s.view
        options.contrast = contrast == .increased
        if options.contrast { options.grid = false }
        let art = ArtworkView(
            board: pcb ? s.board : nil, sheet: pcb ? nil : s.sheet,
            pose: pcb ? s.boardPose : s.sheetPose, options: options, frame: .zero)
        return TouchDrawing(art: art, pose: pcb ? $s.boardPose : $s.sheetPose, pick: s.pick)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pcb ? "Circuit board" : "Schematic")
            .accessibilityValue(s.summary)
            .accessibilityAction(named: "Zoom in") {
                if pcb {
                    s.boardPose.zoom = min(120, s.boardPose.zoom * 1.5)
                } else {
                    s.sheetPose.zoom = min(120, s.sheetPose.zoom * 1.5)
                }
            }
            .accessibilityAction(named: "Zoom to fit") { s.fit() }
            .accessibilityAction(named: "Browse nets") {
                s.category = 1
                visibility = .all
            }
            .accessibilityAction(named: "Browse parts") {
                s.category = 2
                visibility = .all
            }
    }
    var detail: some View {
        VStack(spacing: 0) {
            if s.board != nil && s.sheet != nil {
                Picker("View", selection: $s.panel) {
                    ForEach(Panel.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                }.pickerStyle(.segmented).frame(maxWidth: 360).padding(8)
            }
            if s.panel == .both {
                GeometryReader { g in
                    let layout =
                        g.size.width >= g.size.height
                        ? AnyLayout(HStackLayout(spacing: 1)) : AnyLayout(VStackLayout(spacing: 1))
                    layout {
                        canvas(true)
                        canvas(false)
                    }
                }
            } else {
                canvas(s.panel == .board)
            }
            if s.panel != .schematic && s.boardPose.angled, let board = s.board, board.layers.count > 1 {
                StackControl(board: board, extra: $s.boardPose.gap, thickness: $s.view.thicknessOverride)
                    .id(board.url).padding(.horizontal).padding(.top, 6).frame(minHeight: 44)
            }
            HStack {
                Text(s.summary).font(.callout).lineLimit(2)
                if s.view.selection != nil {
                    Button {
                        s.choose(nil)
                    } label: {
                        Label("Clear", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                    }
                }
                Spacer()
                Button {
                    s.fit()
                } label: {
                    Label("Fit", systemImage: "arrow.up.left.and.arrow.down.right").labelStyle(.iconOnly)
                }
            }.padding(.horizontal).frame(minHeight: 52)
        }
        .navigationTitle(s.panel == .schematic ? s.sheet?.pageName ?? "" : s.board?.url.stem ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if s.panel != .schematic {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        s.stack()
                    } label: {
                        Label(s.boardPose.angled ? "Collapse" : "Stack", systemImage: "square.3.layers.3d")
                    }
                    Menu {
                        Button("Top") {
                            s.view.hidden.removeAll()
                            s.boardPose = Pose()
                        }
                        Button("Bottom") {
                            s.view.hidden.removeAll()
                            s.boardPose = Pose(flipped: true)
                        }
                        Toggle("Populated Board", isOn: $s.view.bodies)
                        Toggle("Reference Labels", isOn: $s.view.labels)
                        Toggle("Silkscreen", isOn: $s.view.silk)
                        Toggle("Copper Zones", isOn: $s.view.fills)
                        Toggle("Via Connections", isOn: $s.view.holes)
                    } label: {
                        Label("Display", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
    }
}

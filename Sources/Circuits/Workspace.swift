import SwiftUI
import UniformTypeIdentifiers

// The property wrapper also works with the stand-alone Command Line Tools.
typealias LocalValue<T> = SwiftUI.State<T>

struct WorkArea: View {
    @StateObject private var s = Studio()
    @LocalValue private var dropping = false
    var body: some View {
        Group {
            if s.project == nil {
                Welcome(s: s)
            } else {
                NavigationSplitView(columnVisibility: $s.sidebar) {
                    NavColumn(s: s)
                        .navigationSplitViewColumnWidth(min: 205, ideal: 256, max: 350)
                } detail: {
                    Detail(s: s)
                        .inspector(isPresented: $s.showInspector) {
                            InspectorColumn(s: s).inspectorColumnWidth(min: 225, ideal: 266, max: 380)
                        }
                }
                .navigationSplitViewStyle(.balanced)
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            s.openPanel()
                        } label: {
                            Label("Open", systemImage: "folder")
                        }
                        .help("Open a KiCad file or folder (⌘O)")
                    }
                    ToolbarItem(placement: .principal) {
                        Picker("View", selection: $s.mode) {
                            ForEach(
                                Mode.allCases.filter {
                                    ($0 == .board || s.sheet != nil) && ($0 == .sheet || s.board != nil)
                                }, id: \.self
                            ) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        if s.mode != .sheet {
                            Menu {
                                Toggle("Populated Board", isOn: $s.options.bodies)
                                Toggle("Reference Labels", isOn: $s.options.labels)
                                Toggle("Silkscreen", isOn: $s.options.silk)
                                Toggle("Copper Zones", isOn: $s.options.fills)
                                Toggle("Via Connections in 3D", isOn: $s.options.holes)
                                Toggle("Background Dots", isOn: $s.options.grid)
                                if s.mode == .both { Toggle("Highlight Sheet on Board", isOn: $s.options.mapSheet) }
                            } label: {
                                Label("Display", systemImage: "slider.horizontal.3")
                            }.help("Board display options")
                        }
                        Menu {
                            Button("Copy View") { s.export(.png, copy: true) }
                            Divider()
                            Button("Export PNG…") { s.export(.png) }
                            Button("Export PDF…") { s.export(.pdf) }
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }.help("Copy or export this view")
                        Button {
                            s.showInspector.toggle()
                        } label: {
                            Label("Inspector", systemImage: "sidebar.right")
                        }
                        .help("Toggle inspector (⌘I)")
                    }
                }
            }
        }
        .navigationTitle(s.title)
        .onChange(of: s.mode) { _, _ in
            s.preview(nil)
            if s.selection != nil && s.catalog == nil { s.focus() }
        }
        .onExitCommand {
            s.dismissSearch()
            s.clear()
        }
        .frame(minWidth: 810, minHeight: 540)
        .focusedSceneObject(s)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 18).fill(Color.sea.opacity(0.11)).strokeBorder(
                    Color.mintTrace, lineWidth: 3
                ).padding(5)
                    .allowsHitTesting(false)
            }
            if let file = s.loading {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.small)
                    Text("Opening \(file)…").lineLimit(1)
                    Button("Cancel") { s.reading?.cancel() }
                }.padding(25).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropping) { items in
            guard let item = items.first else { return false }
            item.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    Task { @MainActor in s.open(url) }
                }
            }
            return true
        }
        .onOpenURL { s.open($0) }
        .onAppear {
            guard !s.appeared else { return }
            s.appeared = true
            if CommandLine.arguments.count == 2, !CommandLine.arguments[1].hasPrefix("-"),
                FileManager.default.fileExists(atPath: CommandLine.arguments[1])
            {
                s.open(URL(fileURLWithPath: CommandLine.arguments[1]))
            }
        }
        .alert("Circuits", isPresented: Binding(get: { s.problem != nil }, set: { if !$0 { s.problem = nil } })) {
            Button("OK") { s.problem = nil }
        } message: {
            Text(s.problem ?? "")
        }
        .sheet(isPresented: $s.help) { Guide(s: s) }
    }
}

struct Welcome: View {
    @ObservedObject var s: Studio
    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(red: 0.09, green: 0.19, blue: 0.21), Color(red: 0.06, green: 0.075, blue: 0.10)],
                center: UnitPoint(x: 0.5, y: 0.34), startRadius: 0, endRadius: 480)
            Canvas { c, size in
                for x in stride(from: 10.0, to: size.width, by: 24.0) {
                    for y in stride(from: 10.0, to: size.height, by: 24.0) {
                        c.fill(
                            Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)),
                            with: .color(.white.opacity(0.10)))
                    }
                }
            }
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 140, height: 140)
                Text("Circuits").font(.system(size: 40, weight: .semibold)).tracking(-1.3)
                Text("Drop a KiCad file or folder here.").font(.title3).foregroundStyle(.secondary)
                Button {
                    s.openPanel()
                } label: {
                    Label("Open…", systemImage: "folder").frame(minWidth: 124, minHeight: 25)
                }.buttonStyle(.borderedProminent).controlSize(.large).tint(.sea).padding(.top, 12)
                if !s.recents.isEmpty {
                    VStack(spacing: 2) {
                        SectionTitle("Open Recent") { EmptyView() }
                        ForEach(s.recents.prefix(3), id: \.self) { path in
                            let url = URL(fileURLWithPath: path)
                            Button {
                                s.open(url, recent: true)
                            } label: {
                                HStack {
                                    Image(systemName: url.hasDirectoryPath ? "folder" : "doc")
                                        .foregroundStyle(Color.mintTrace)
                                    Text(url.lastPathComponent).lineLimit(1)
                                    Spacer()
                                    Text(url.parent.lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }.buttonStyle(HighlightRow()).help(path)
                        }
                    }.frame(width: 348)
                }
            }
        }.environment(\.colorScheme, .dark).ignoresSafeArea()
    }
}

struct Detail: View {
    @ObservedObject var s: Studio
    var body: some View {
        HStack(spacing: 0) {
            if s.mode != .sheet && s.board != nil { Pane(s: s, lens: s.pcbLens, pcb: true) }
            if s.mode == .both { Divider() }
            if s.mode != .board && s.sheet != nil { Pane(s: s, lens: s.paperLens, pcb: false) }
        }
    }
}

struct Pane: View {
    @ObservedObject var s: Studio
    @ObservedObject var lens: Lens
    var pcb: Bool
    var body: some View {
        ZStack {
            DrawingSurface(studio: s, pcb: pcb)
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    if pcb {
                        ViewThatFits(in: .horizontal) {
                            orientation
                            compact
                        }
                        Spacer(minLength: 0)
                        if let b = s.board, s.mode != .both {
                            Text("\(b.bounds.width.nice) × \(b.bounds.height.nice) mm")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                                .lineLimit(1).fixedSize()
                        }
                    } else {
                        sheetHeader
                        Spacer(minLength: 0)
                    }
                }
                Spacer(minLength: 0)
                if pcb && lens.pose.angled {
                    HStack(spacing: 9) {
                        Image(systemName: "square.3.layers.3d.down.left").accessibilityHidden(true)
                        Slider(value: Binding(get: { lens.pose.gap }, set: { lens.space($0) }), in: 0...1.4)
                            .controlSize(.small).frame(idealWidth: 144, maxWidth: 166)
                            .tint(Color.mintTrace).help("Separate copper layers").accessibilityLabel("Layer spacing")
                            .accessibilityValue("\(Int(lens.pose.gap / 1.4 * 100)) percent")
                        Image(systemName: "square.3.layers.3d").accessibilityHidden(true)
                    }.font(.system(size: 13)).padding(.horizontal, 14).frame(height: 34).instrument()
                }
                HStack(spacing: 0) {
                    key("minus", "Zoom out") { lens.zoom(1 / 1.3) }
                    Button {
                        lens.fit()
                    } label: {
                        Text("\(Int((lens.pose.zoom*100).rounded()))%").monospacedDigit().font(
                            .system(size: 12, weight: .medium)
                        )
                        .frame(minWidth: 47, minHeight: 28)
                    }.buttonStyle(.plain).help("Zoom to fit")
                    key("plus", "Zoom in") { lens.zoom(1.3) }
                    Divider().frame(height: 16).padding(.horizontal, 5)
                    key("arrow.up.left.and.arrow.down.right", "Zoom to fit (⌘0)") { lens.fit() }
                }.padding(4).instrument()
            }.padding(.horizontal, 16).padding(.vertical, 14)
        }
        .frame(minWidth: 160, maxWidth: .infinity, maxHeight: .infinity)
        .clipped().environment(\.colorScheme, pcb ? .dark : .light)
    }
    var orientation: some View {
        HStack(spacing: 2) {
            chip("Top", "square", !lens.pose.angled && !lens.pose.flipped) { s.top() }
            chip("Bottom", "arrow.triangle.2.circlepath", !lens.pose.angled && lens.pose.flipped) { s.top(true) }
            chip("Stack", "square.3.layers.3d", lens.pose.angled) { s.stack() }
            Divider().frame(height: 16).padding(.horizontal, 5)
            key("cube", "Toggle component bodies (⌘B)", s.options.bodies) { s.options.bodies.toggle() }
        }.padding(4).instrument().fixedSize()
    }
    var compact: some View {
        HStack(spacing: 2) {
            key("square", "Top view") { s.top() }
            key("arrow.triangle.2.circlepath", "Bottom view", lens.pose.flipped) { s.top(true) }
            key("square.3.layers.3d", "Explode layers", lens.pose.angled) { s.stack() }
            key("cube", "Component bodies", s.options.bodies) { s.options.bodies.toggle() }
        }.padding(4).instrument()
    }
    var sheetHeader: some View {
        HStack(spacing: 1) {
            if let p = s.project, let sh = s.sheet {
                Menu {
                    ForEach(s.pages, id: \.self) { i in
                        Button(p.sheets[i].pageName) { s.chooseSheet(i) }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "doc")
                        Text(sh.pageName).lineLimit(1).truncationMode(.tail)
                        Image(systemName: "chevron.down").font(.caption)
                    }.font(.system(size: 12, weight: .medium))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 225, alignment: .leading).padding(.horizontal, 8)
            }
            if s.pages.count > 1 {
                key("chevron.left", "Previous sheet") { browse(-1) }
                key("chevron.right", "Next sheet") { browse(1) }
            }
        }.padding(4).instrument()
    }
    func browse(_ d: Int) {
        if let i = s.sheetID, let pos = s.pages.firstIndex(of: i) {
            s.chooseSheet(s.pages[(pos + d + s.pages.count) % s.pages.count])
        }
    }
    func key(_ icon: String, _ hint: String, _ active: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 29, height: 27)
                .foregroundStyle(active ? Color.mintTrace : Color.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).help(hint).accessibilityLabel(hint).accessibilityAddTraits(active ? .isSelected : [])
    }
    func chip(_ label: String, _ icon: String, _ active: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(label)
            }
            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).frame(height: 27)
            .foregroundStyle(active ? Color.mintTrace : .primary)
            .background(.white.opacity(active ? 0.13 : 0), in: Capsule())
            .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : []).help(
            label == "Stack" ? "Explode copper layers, then drag to orbit (⌘3)" : "Return to \(label.lowercased()) view"
        )
    }
}
extension View {
    func instrument() -> some View {
        background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(.primary.opacity(0.11), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.10), radius: 7, y: 2)
    }
}
struct Guide: View {
    @ObservedObject var s: Studio
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Exploring a design").font(.title.bold())
            Text(
                "Open a file or drop a folder onto the window. Circuits reads boards and schematics locally. It never saves changes to them."
            )
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                guide(
                    "Pan and zoom",
                    "Drag or scroll with two fingers. Pinch or use the mouse wheel to zoom. Double-click to focus.")
                guide(
                    "Trace a net",
                    "Click a trace, via or wire. Option-click a pad to follow its net. Click a sidebar count and use ↑ ↓ to browse. Return focuses the selection. Esc closes the list."
                )
                guide(
                    "See both sides",
                    "Choose Both, then hover to locate a part in each view. Select a part to find its sheet. Click an overview block to open it."
                )
                guide(
                    "Explore the stack",
                    "Click a layer name to isolate it or an eye to hide it. Drag the stack to rotate it freely. Space-drag pans. Option and the arrow keys rotate in steps."
                )
                guide(
                    "Shortcuts",
                    "⌘F  Find a part or net      ⌘I  Inspector\n⌘0  Fit      ⌘3  Stack      ⌘B  Parts      Esc  Clear\n[  ]  Step through layers or sheets"
                )
            }
            Divider()
            Text(
                "Component shapes are approximate. Select a part to see its height source. Stack spacing is illustrative. Highlighting shows connectivity, without implying current direction or timing."
            ).font(.callout).foregroundStyle(.secondary)
            DisclosureGroup("Privacy") {
                Text(
                    "Circuits processes files on this device. It sends no project data or analytics. Recent items are saved locally. Use File → Open Recent → Clear Menu to remove them. Exported files go where you choose. Datasheet links open in your browser."
                ).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Done") { s.help = false }.keyboardShortcut(.defaultAction)
            }
        }.frame(width: 470).padding(28)
    }
    func guide(_ name: String, _ text: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name).fontWeight(.semibold)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

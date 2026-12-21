import SwiftUI

extension Color {
    static let mintTrace = Color(red: 0.27, green: 0.9, blue: 0.79)
    static let sea = Color(red: 0.05, green: 0.59, blue: 0.54)
}

struct HighlightRow: ButtonStyle {
    var current = false
    func makeBody(configuration: Configuration) -> some View {
        HoverRow(content: configuration.label, current: current, pressed: configuration.isPressed)
    }
    struct HoverRow: View {
        let content: ButtonStyleConfiguration.Label
        let current, pressed: Bool
        @LocalValue private var hover = false
        var body: some View {
            content.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9).frame(minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            current
                                ? Color.accentColor.opacity(pressed ? 0.32 : 0.19)
                                : Color.primary.opacity(pressed ? 0.12 : (hover ? 0.06 : 0)))
                )
                .contentShape(Rectangle()).onHover { hover = $0 }
        }
    }
}

struct SectionTitle<T: View>: View {
    let title: String
    let trailing: T
    init(_ title: String, @ViewBuilder _ trailing: () -> T) {
        self.title = title
        self.trailing = trailing()
    }
    var body: some View {
        HStack {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            Spacer()
            trailing.font(.caption)
        }.padding(.horizontal, 9).padding(.top, 13).padding(.bottom, 4)
    }
}

struct NavColumn: View {
    @ObservedObject var s: Studio
    @FocusState private var typing: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(
                    s.catalog == .nets ? "Filter nets" : (s.catalog == .parts ? "Filter parts" : "Find part or net"),
                    text: $s.query
                )
                .textFieldStyle(.plain).focused($typing)
                .onSubmit { if let first = s.matches.first { go(first) } }
                .onExitCommand {
                    typing = false
                    s.dismissSearch()
                }
                if !s.query.isEmpty || s.catalog != nil {
                    Button {
                        s.dismissSearch()
                        typing = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(.plain).accessibilityLabel("Close browser and clear search")
                } else {
                    Text("⌘F").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10).stroke(
                    typing ? Color.accentColor : .primary.opacity(0.07), lineWidth: typing ? 2 : 1)
            )
            .padding(.horizontal, 13).padding(.top, 8).padding(.bottom, 6)
            .onChange(of: s.focusSearch) { _, _ in typing = true }
            .onAppear { if s.focusSearch > 0 && s.query.isEmpty { typing = true } }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        if !s.query.trimmed.isEmpty || s.catalog != nil {
                            LazyVStack(spacing: 2) { results }.id(s.query + (s.catalog?.rawValue ?? ""))
                        } else if let project = s.project {
                            if !project.boards.isEmpty {
                                SectionTitle("Boards") { Text("\(project.boards.count)").foregroundStyle(.tertiary) }
                                ForEach(project.boards.indices, id: \.self) { i in
                                    let board = project.boards[i]
                                    Button {
                                        s.chooseBoard(i)
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: "cpu").foregroundStyle(Color.sea).font(.system(size: 16))
                                            Text(board.url.stem).fontWeight(.medium).lineLimit(1).truncationMode(
                                                .middle)
                                        }
                                    }.buttonStyle(HighlightRow(current: s.boardID == i && s.mode != .sheet))
                                        .accessibilityAddTraits(s.boardID == i && s.mode != .sheet ? .isSelected : [])
                                        .help(board.url.path).id(board.url)
                                }
                            }
                            if !project.sheets.isEmpty {
                                SectionTitle("Schematics") {
                                    Text("\(project.sheets.count)").foregroundStyle(.tertiary)
                                }
                                ForEach(project.sheetOrder, id: \.self) { i in
                                    let sheet = project.sheets[i]
                                    let depth = project.sheetDepth[i] ?? 0
                                    Button {
                                        s.chooseSheet(i)
                                    } label: {
                                        HStack(spacing: 8) {
                                            if depth > 0 { Color.clear.frame(width: CGFloat(min(3, depth)) * 4) }
                                            Image(systemName: sheet.links.isEmpty ? "doc" : "square.stack.3d.up")
                                                .frame(width: 15).foregroundStyle(.secondary)
                                            Text(sheet.pageName).lineLimit(1).minimumScaleFactor(0.89)
                                            if let sel = s.selection, sheet.contains(sel), s.pages.contains(i) {
                                                Spacer(minLength: 1)
                                                Circle().fill(.orange).frame(width: 6, height: 6)
                                            }
                                        }
                                    }.buttonStyle(HighlightRow(current: s.sheetID == i && s.mode != .board))
                                        .accessibilityAddTraits(s.sheetID == i && s.mode != .board ? .isSelected : [])
                                        .help(sheet.url.path).id(sheet.url)
                                }
                            }
                            if let board = s.board, s.mode != .sheet {
                                Divider().padding(.horizontal, 8).padding(.top, 12)
                                LayerList(s: s, board: board)
                            }
                            if s.mode == .both {
                                Toggle("Highlight sheet on board", isOn: $s.options.mapSheet)
                                    .toggleStyle(.switch).controlSize(.small).padding(.top, 12).padding(.horizontal, 8)
                            }
                        }
                    }.padding(.horizontal, 11).padding(.bottom, 14)
                }.onChange(of: s.selection) { _, sel in
                    if s.catalog != nil, let sel { proxy.scrollTo(sel) }
                }.onChange(of: s.catalog) { _, kind in
                    if kind != nil, let sel = s.selection { proxy.scrollTo(sel) }
                }
            }
            Divider()
            HStack {
                if !s.inspectionIssues.isEmpty {
                    Button {
                        s.showInspector = true
                    } label: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }.help("Show reading notes").accessibilityLabel("Show reading notes")
                }
                if let b = s.board {
                    HStack(spacing: 5) {
                        Button("\(b.parts.count) parts") {
                            typing = false
                            if s.catalog == .parts { s.dismissSearch() } else { s.browse(.parts) }
                        }.accessibilityAddTraits(s.catalog == .parts ? .isSelected : [])
                            .foregroundStyle(s.catalog == .parts ? Color.accentColor : Color.secondary)
                            .help("Browse all components")
                        Text("·")
                        Button("\(b.nets.count) nets") {
                            typing = false
                            if s.catalog == .nets { s.dismissSearch() } else { s.browse(.nets) }
                        }.accessibilityAddTraits(s.catalog == .nets ? .isSelected : [])
                            .foregroundStyle(s.catalog == .nets ? Color.accentColor : Color.secondary)
                            .help("Browse all connections")
                    }.font(.callout).foregroundStyle(.secondary)
                } else if let p = s.project {
                    Text("\(p.sheets.count) sheets").foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    s.help = true
                } label: {
                    Image(systemName: "questionmark.circle").font(.system(size: 15))
                }.help("Controls and shortcuts").accessibilityLabel("Controls and shortcuts")
            }.buttonStyle(.plain).padding(.horizontal, 17).frame(height: 44)
        }
    }
    func go(_ match: Match) {
        typing = false
        s.select(match.target, zoom: s.catalog == nil)
    }
    @ViewBuilder var results: some View {
        let matches = s.matches
        SectionTitle(s.query.isEmpty ? (s.catalog?.rawValue ?? "Results") : "Results") {
            Text("\(matches.count)").foregroundStyle(.secondary)
        }
        if s.catalog != nil {
            Text("↑ ↓  Browse     ↩  Focus     esc  Close").font(.caption).foregroundStyle(.secondary).padding(
                .bottom, 5
            )
            .accessibilityLabel("Use up and down arrows to browse. Return to focus. Escape to close.")
        }
        if matches.isEmpty { Text("No matching parts or nets").foregroundStyle(.secondary).padding(.vertical) }
        ForEach(matches) { m in
            Button {
                go(m)
            } label: {
                HStack {
                    Image(systemName: m.target.isPart ? "cpu" : "point.3.connected.trianglepath.dotted")
                        .foregroundStyle(.secondary)
                    Text(m.target.name.displayName).font(.system(.body, design: .monospaced)).lineLimit(1)
                    Spacer(minLength: 3)
                    if m.target == s.selection {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor).accessibilityHidden(true)
                    }
                    Text(m.description).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }.buttonStyle(HighlightRow(current: m.target == s.selection))
                .accessibilityAddTraits(m.target == s.selection ? .isSelected : [])
                .help(m.target.name.displayName).id(m.id)
        }
    }
}

struct LayerList: View {
    @ObservedObject var s: Studio
    var board: Board
    var body: some View {
        SectionTitle("Copper layers") {
            Button("Show All") { s.isolate(nil) }.buttonStyle(.link).disabled(s.options.hidden.isEmpty)
        }
        ForEach(board.layers, id: \.self) { l in
            let off = s.options.hidden.contains(l)
            let solo = !off && s.options.hidden.count == board.layers.count - 1
            HStack(spacing: 3) {
                Button {
                    s.isolate(solo ? nil : l)
                } label: {
                    HStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 3).fill(Color(cgColor: ink(layerInk(l))))
                            .frame(width: 16, height: 10).rotationEffect(.degrees(-18))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3).stroke(.black.opacity(0.12)).rotationEffect(
                                    .degrees(-18)))
                        Text(layerTitle(l))
                        Spacer(minLength: 2)
                        Text(l).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }.buttonStyle(HighlightRow(current: solo)).opacity(off ? 0.51 : 1).help(
                    solo ? "Show all layers" : "Isolate \(l)"
                ).accessibilityValue(solo ? "Isolated" : (off ? "Hidden" : "Visible"))
                Button {
                    if off {
                        s.options.hidden.remove(l)
                    } else if solo {
                        s.isolate(nil)
                    } else {
                        s.options.hidden.insert(l)
                    }
                } label: {
                    Image(systemName: off ? "eye.slash" : "eye").frame(width: 26, height: 27)
                        .foregroundStyle(off ? .tertiary : .secondary).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(
                    off ? "Show \(layerTitle(l))" : (solo ? "Show all layers" : "Hide \(layerTitle(l))")
                ).help(off ? "Show \(l)" : (solo ? "Show all" : "Hide \(l)"))
            }
        }
    }
}

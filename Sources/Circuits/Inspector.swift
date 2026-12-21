import SwiftUI

struct InspectorColumn: View {
    @ObservedObject var s: Studio
    private var part: Part? { s.board?.parts.first { $0.ref == s.options.part } }
    private var sym: Symbol? { s.sheet?.symbols.first { $0.ref == s.options.part } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                if let target = s.selection {
                    HStack {
                        Label(
                            target.isPart ? "Component" : "Net",
                            systemImage: target.isPart ? "cpu" : "point.3.connected.trianglepath.dotted"
                        )
                        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            s.options.selection = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear selection").accessibilityLabel(
                            "Clear selection")
                    }.padding(.horizontal, 9)
                    Text(target.name.displayName).font(.system(size: 25, weight: .semibold, design: .monospaced))
                        .lineLimit(3).textSelection(.enabled).padding(.horizontal, 9)
                    if target.isPart {
                        Text(sym?.value ?? part?.value ?? "").font(.title3).foregroundStyle(.secondary)
                            .textSelection(.enabled).padding(.horizontal, 9)
                    }
                    HStack {
                        Button {
                            s.focus()
                        } label: {
                            Label("Focus", systemImage: "scope")
                        }
                        if s.board != nil && s.sheet != nil && s.mode != .both {
                            Button {
                                s.mode = .both
                                s.focus()
                            } label: {
                                Label("Both", systemImage: "rectangle.split.2x1")
                            }
                        }
                    }.padding(9)
                    if target.isPart { component(target.name) } else { net(target.name) }
                    linkedSheets(target)
                } else {
                    Text(s.title).font(.title2.bold()).textSelection(.enabled).padding(.horizontal, 9)
                    if let board = s.board {
                        if !board.title.isEmpty {
                            Text(board.title).foregroundStyle(.secondary).padding(.horizontal, 9)
                        }
                        SectionTitle("Board") { EmptyView() }
                        row("Size", "\(board.bounds.width.nice) × \(board.bounds.height.nice) mm")
                        row(
                            "Thickness",
                            "\((s.options.thicknessOverride ?? board.physicalThickness).nice) mm · \(s.options.thicknessOverride == nil ? board.thicknessSource : "Custom")"
                        )
                        if !board.revision.isEmpty { row("Revision", board.revision) }
                        row("Components", "\(board.parts.count)")
                        row("Nets", "\(board.nets.count)")
                        row("Vias", "\(board.vias.count)")
                        SectionTitle("Copper") { EmptyView() }
                        ForEach(board.layers, id: \.self) { l in
                            Button {
                                s.isolate(l)
                            } label: {
                                HStack {
                                    Circle().fill(Color(cgColor: ink(layerInk(l)))).frame(width: 9, height: 9)
                                    Text(l)
                                    Spacer()
                                    if let t = board.copper[l] {
                                        Text("\((t*1000).nice) μm").foregroundStyle(.secondary)
                                    }
                                }
                            }.buttonStyle(HighlightRow())
                        }
                    }
                    if let sheet = s.sheet {
                        SectionTitle("Sheet") { EmptyView() }
                        Text(sheet.pageName).fontWeight(.medium).padding(.horizontal, 9)
                        row("Symbols", "\(sheet.symbols.count)")
                        row("Nets", "\(sheet.nets.count)")
                    }
                    if let url = s.mode == .sheet ? s.sheet?.url : s.board?.url {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } label: {
                            Label("Reveal in Finder", systemImage: "folder")
                        }.padding(9)
                    }
                }
                if !s.inspectionIssues.isEmpty {
                    SectionTitle("Reading notes") {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    ForEach(Array(s.inspectionIssues.enumerated()), id: \.offset) { item in
                        Text(item.element).font(.callout).foregroundStyle(.secondary).padding(.horizontal, 9)
                    }
                }
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }.id(s.selection)
    }
    func row(_ caption: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(caption).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).textSelection(.enabled)
        }.padding(.horizontal, 9).padding(.vertical, 3)
    }
    @ViewBuilder func component(_ ref: String) -> some View {
        let fields = (sym?.fields ?? [:]).merging(part?.fields ?? [:]) { a, b in b.isEmpty ? a : b }
        if let part {
            row("Side", layerTitle(part.layer))
            if part.hasBody {
                row("Body height", "\(part.height.mm.nice) mm · \(part.height.source)")
                if !part.model.isEmpty {
                    row("Model reference", (part.model as NSString).lastPathComponent)
                }
            }
            row("Position", "\(part.origin.x.nice), \(part.origin.y.nice) mm")
            if part.dnp { row("Assembly", "Do not populate") }
        }
        if let value = part?.footprint ?? fields["Footprint"], !value.isEmpty {
            Text(value).font(.caption).textSelection(.enabled).foregroundStyle(.secondary).padding(.horizontal, 9)
        }
        ForEach(fields.keys.sorted(), id: \.self) { key in
            if !["Reference", "Value", "Footprint", "Datasheet"].contains(key), let value = fields[key],
                !value.isEmpty && value != "~"
            {
                row(key, value)
            }
        }
        if let path = fields["Datasheet"], let url = URL(string: path),
            ["http", "https"].contains(url.scheme?.lowercased() ?? "")
        {
            Link(destination: url) { Label("Datasheet", systemImage: "arrow.up.right.square") }.padding(9)
        }
        let pins = pinRows()
        SectionTitle("Pins") { Text("\(pins.count)").foregroundStyle(.secondary) }
        ForEach(pins.indices, id: \.self) { i in
            let p = pins[i]
            Button {
                s.select(.net(p.2))
            } label: {
                HStack {
                    Text(p.0).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary).frame(
                        minWidth: 22, alignment: .leading)
                    Text(p.1).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(p.2.connected ? p.2.displayName : "—").lineLimit(1).foregroundStyle(Color.sea).fontWeight(
                        .medium)
                }
            }.buttonStyle(HighlightRow()).disabled(!p.2.connected)
                .onHover { on in s.preview(on && p.2.connected ? .net(p.2) : nil) }
        }
    }
    func pinRows() -> [(String, String, String)] {
        var parts = [(String, String, String)]()
        var seen = Set<String>()
        for pin in sym?.pins ?? [] {
            parts.append((pin.number, pin.name == "~" || pin.name == pin.number ? "" : pin.name, pin.net))
            seen.insert(pin.number)
        }
        for pad in part?.pads ?? [] where !pad.number.isEmpty && seen.insert(pad.number).inserted {
            parts.append((pad.number, "", pad.net))
        }
        return parts.sorted { $0.0.before($1.0) }
    }
    @ViewBuilder func net(_ name: String) -> some View {
        if let b = s.board {
            let routes = b.tracks.filter { $0.net == name }
            row("Trace length", "\(routes.reduce(CGFloat.zero) { $0+$1.length }.nice) mm")
            row("Vias", "\(b.vias.filter { $0.net == name }.count)")
            let layers = b.layers.filter { layer in
                routes.contains(where: { $0.layer == layer })
                    || b.zones.contains(where: { $0.net == name && $0.layer == layer })
            }
            if !layers.isEmpty { row("Copper", layers.joined(separator: ", ")) }
        }
        let ends = endpoints(name)
        SectionTitle("Connections") { Text("\(ends.count)").foregroundStyle(.secondary) }
        ForEach(ends.indices, id: \.self) { i in
            let pair = ends[i]
            Button {
                s.select(.part(pair.0), zoom: true)
            } label: {
                HStack {
                    Text(pair.0).font(.system(.body, design: .monospaced))
                    Spacer()
                    Text("Pin \(pair.1)").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                }
            }.buttonStyle(HighlightRow())
                .onHover { on in s.preview(on ? .part(pair.0) : nil) }
        }
    }
    func endpoints(_ name: String) -> [(String, String)] {
        var list = [(String, String)]()
        for p in s.board?.pads ?? [] where p.net == name { list.append((p.ref, p.number)) }
        if list.isEmpty, let project = s.project {
            for i in s.pages {
                for symbol in project.sheets[i].symbols {
                    for p in symbol.pins where p.net == name { list.append((symbol.ref, p.number)) }
                }
            }
        }
        return list.sorted { $0.0 == $1.0 ? $0.1.before($1.1) : $0.0.before($1.0) }
    }
    @ViewBuilder func linkedSheets(_ target: Selection) -> some View {
        if let p = s.project {
            let pages = s.pages.filter { p.sheets[$0].contains(target) }
            if !pages.isEmpty {
                SectionTitle("Appears on") { EmptyView() }
                ForEach(pages, id: \.self) { i in
                    Button {
                        s.chooseSheet(i)
                        s.focus()
                    } label: {
                        Label(p.sheets[i].pageName, systemImage: "doc").lineLimit(2)
                    }.buttonStyle(HighlightRow(current: i == s.sheetID && s.mode != .board))
                }
            }
        }
    }
}

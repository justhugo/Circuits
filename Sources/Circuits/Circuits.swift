import SwiftUI

#if !CHECKS
    @main
    struct CircuitsApp: App {
        var body: some Scene {
            WindowGroup {
                WorkArea()
            }
            .defaultSize(width: 1310, height: 845)
            .windowResizability(.contentMinSize)
            .commands {
                ViewerCommands()
                SidebarCommands()
            }
        }
    }
#endif

struct ViewerCommands: Commands {
    @FocusedObject var s: Studio?
    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open…") { s?.openPanel() }.keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(s?.recents ?? [], id: \.self) { path in
                    Button(URL(fileURLWithPath: path).lastPathComponent) {
                        s?.open(URL(fileURLWithPath: path), recent: true)
                    }
                }
                Divider()
                Button("Clear Menu") {
                    s?.recents = []
                    UserDefaults.standard.removeObject(forKey: "Opened")
                    UserDefaults.standard.removeObject(forKey: "RecentBookmarks")
                    NSDocumentController.shared.clearRecentDocuments(nil)
                }
            }
            Button("Reload") { if let url = s?.project?.source { s?.open(url, recent: true) } }
                .disabled(s?.project == nil).keyboardShortcut("r")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Export View as PNG…") { s?.export(.png) }.disabled(s?.project == nil).keyboardShortcut(
                "e", modifiers: [.command, .shift])
            Button("Export View as PDF…") { s?.export(.pdf) }.disabled(s?.project == nil)
        }
        CommandGroup(after: .pasteboard) {
            Button("Copy View") { s?.export(.png, copy: true) }.disabled(s?.project == nil).keyboardShortcut(
                "c", modifiers: [.command, .shift])
            Button("Find Part or Net…") { s?.search() }.disabled(s?.project == nil).keyboardShortcut("f")
            Button("Browse Nets") { s?.browse(.nets) }.disabled(s?.project == nil).keyboardShortcut(
                "n", modifiers: [.option, .command])
            Button("Browse Parts") { s?.browse(.parts) }.disabled(s?.project == nil).keyboardShortcut(
                "p", modifiers: [.option, .command])
            Button("Clear Selection") {
                s?.dismissSearch()
                s?.clear()
            }.disabled(s?.selection == nil && s?.catalog == nil).keyboardShortcut(
                .escape, modifiers: [])
        }
        CommandGroup(after: .toolbar) {
            Button("Board") { s?.mode = .board }.disabled(s?.board == nil).keyboardShortcut("1")
            Button("Schematic") { s?.mode = .sheet }.disabled(s?.sheet == nil).keyboardShortcut("2")
            Button("Both") { s?.mode = .both }.disabled(s?.sheet == nil || s?.board == nil).keyboardShortcut("4")
            Divider()
            Button("Toggle 3D Stack") { s?.stack() }.disabled(s?.board == nil).keyboardShortcut("3")
            Button("Top View") { s?.top() }.disabled(s?.board == nil).keyboardShortcut(
                "t", modifiers: [.command, .shift])
            Button("Bottom View") { s?.top(true) }.disabled(s?.board == nil).keyboardShortcut(
                "b", modifiers: [.command, .shift])
            Button("Toggle Component Bodies") { s?.options.bodies.toggle() }.disabled(s?.board == nil).keyboardShortcut(
                "b")
            Button("Previous Layer or Sheet") { s?.step(-1) }.keyboardShortcut("[", modifiers: [])
            Button("Next Layer or Sheet") { s?.step(1) }.keyboardShortcut("]", modifiers: [])
            Button("Show All Layers") { s?.isolate(nil) }.disabled(s?.board == nil).keyboardShortcut(
                "a", modifiers: [.command, .shift])
            Divider()
            Button("Zoom In") { s?.lens.zoom(1.3) }.keyboardShortcut("=")
            Button("Zoom Out") { s?.lens.zoom(1 / 1.3) }.keyboardShortcut("-")
            Button("Zoom to Fit") {
                s?.pcbLens.fit()
                s?.paperLens.fit()
            }.keyboardShortcut("0")
            Button("Focus Selection") { s?.focus() }.disabled(s?.selection == nil).keyboardShortcut("9")
            Button("Toggle Inspector") { s?.showInspector.toggle() }.disabled(s?.project == nil).keyboardShortcut("i")
        }
        CommandGroup(replacing: .help) {
            Link(
                "Privacy Policy", destination: URL(string: "https://github.com/justhugo/Circuits/blob/main/PRIVACY.md")!
            )
            Button("Circuits Help") { s?.help = true }.keyboardShortcut("?", modifiers: .command)
        }
    }
}

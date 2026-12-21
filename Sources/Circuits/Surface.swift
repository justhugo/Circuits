import SwiftUI

struct DrawingSurface: NSViewRepresentable {
    @ObservedObject var studio: Studio
    let pcb: Bool
    func makeNSView(context: Context) -> Surface { Surface(studio: studio, pcb: pcb) }
    func updateNSView(_ view: Surface, context: Context) { view.refresh() }
}

@MainActor
final class Surface: NSView {
    weak var studio: Studio?
    let lens: Lens
    let pcb: Bool
    var art: ArtworkView
    private var motion: Timer?
    private var start: CGPoint?
    private var spaceHeld = false
    private var keyMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var dragged = false
    private var orbit = false
    private var hover: Hit?
    private var pointer = CGPoint.zero
    private var oldTracking: NSTrackingArea?
    private var targetMenu: Hit?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    init(studio: Studio, pcb: Bool) {
        self.studio = studio
        self.pcb = pcb
        lens = pcb ? studio.pcbLens : studio.paperLens
        art = ArtworkView(pose: lens.pose, options: studio.options, frame: .zero)
        super.init(frame: .zero)
        lens.surface = self
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(pcb ? "Circuit board" : "Circuit schematic")
        setAccessibilityHelp(
            pcb
                ? "Use Option and the arrow keys to turn the board. Use brackets to step through layers."
                : "Use brackets to change sheets. Find a part or net with Command F.")
        var actions = [
            NSAccessibilityCustomAction(name: "Zoom in") { [weak self] in
                self?.lens.zoom(1.3)
                return true
            },
            NSAccessibilityCustomAction(name: "Zoom to fit") { [weak self] in
                self?.lens.fit()
                return true
            },
            NSAccessibilityCustomAction(name: "Browse nets") { [weak self] in
                self?.studio?.browse(.nets)
                return true
            },
            NSAccessibilityCustomAction(name: "Browse parts") { [weak self] in
                self?.studio?.browse(.parts)
                return true
            },
        ]
        if pcb {
            actions.append(
                NSAccessibilityCustomAction(name: "Top view") { [weak self] in
                    self?.studio?.top()
                    return true
                })
            actions.append(
                NSAccessibilityCustomAction(name: "Toggle stack") { [weak self] in
                    self?.studio?.stack()
                    return true
                })
        }
        setAccessibilityCustomActions(actions)
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        spaceHeld = false
        guard let window else {
            motion?.invalidate()
            return
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceHeld = false }
        }
        // Space can go down before the mouse gives this canvas keyboard focus.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, event.keyCode == 49, let window = self.window else { return event }
            if event.type == .keyUp {
                let held = self.spaceHeld
                self.spaceHeld = false
                return held && window.isKeyWindow ? nil : event
            }
            guard window.isKeyWindow, event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                !(window.firstResponder is NSTextView),
                !NSWorkspace.shared.isVoiceOverEnabled || window.firstResponder === self,
                self.start != nil
                    || self.bounds.contains(self.convert(window.mouseLocationOutsideOfEventStream, from: nil))
            else { return event }
            self.spaceHeld = true
            return nil
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    func refresh() {
        guard let studio else { return }
        let board = pcb ? studio.board : nil
        let sheet = pcb ? nil : studio.sheet
        var options = studio.renderedOptions(board: pcb)
        if art.board?.url != board?.url || art.sheet?.url != sheet?.url { hover = nil }
        options.hover = hover?.target ?? options.hover
        art.options = options
        art.board = board
        art.sheet = sheet
        art.frame = bounds
        setAccessibilityValue(studio.summary(pcb: pcb))
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        art.frame = bounds
        needsDisplay = true
    }
    override func updateTrackingAreas() {
        if let oldTracking { removeTrackingArea(oldTracking) }
        let t = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(t)
        oldTracking = t
        super.updateTrackingAreas()
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        art.frame = bounds
        art.draw(c)
        if pcb && !art.pose.angled {
            let scale = art.projection.scale
            let base = pow(10.0, floor(log10(92 / scale)))
            let unit: CGFloat = [5.0, 2.0, 1.0].first { $0 * base * scale <= 92 } ?? 1
            let length = base * unit
            let a = CGPoint(22, bounds.maxY - 26)
            let b = a + CGPoint(length * scale, 0)
            let color = ink(0xBDD0DB, 0.83)
            c.stroke([a + CGPoint(0, -4), a, b, b + CGPoint(0, -4)], color, 1)
            c.label("\(length.nice) mm", a + CGPoint(0, -13), 10, color, .regular, anchor: 0, mono: true)
        }
        if let hover, !dragged {
            let len = min(CGFloat(hover.text.displayName.count) * 7.4 + 20, bounds.width - 16)
            var p = pointer + CGPoint(12, 26)
            p.x = max(10, min(p.x, bounds.width - len - 10))
            if p.y + 16 > bounds.maxY { p.y -= 54 }
            c.rounded(
                CGRect(x: p.x, y: p.y - 13, width: len, height: 26), 8, ink(0x141922, 0.95), stroke: ink(0xFFFFFF, 0.18)
            )
            c.label(
                hover.text, p + CGPoint(10, 0), 12, ink(0xF5FAFB), .medium, anchor: 0, mono: true, maxWidth: len - 18)
        }
    }
    func move(_ dest: Pose, animated: Bool) {
        motion?.invalidate()
        hover = nil
        art.options.hover = nil
        let from = art.pose
        guard animated, window != nil, from != dest, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            art.pose = dest
            needsDisplay = true
            return
        }
        let time = Date.timeIntervalSinceReferenceDate
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                let t = max(0, min(1, (Date.timeIntervalSinceReferenceDate - time) / 0.28))
                self.art.pose = from.interpolated(to: dest, fraction: t * t * (3 - 2 * t))
                self.needsDisplay = true
                if t >= 1 {
                    timer.invalidate()
                    self.motion = nil
                }
            }
        }
        motion = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    private func local(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    private func activate() {
        motion?.invalidate()
        motion = nil
        studio?.lastBoard = pcb
        studio?.preview(nil)
        hover = nil
        art.options.hover = nil
        needsDisplay = true
    }
    override func mouseMoved(with event: NSEvent) {
        if motion?.isValid == true { return }
        pointer = local(event)
        let h = art.hit(pointer)
        if hover != nil || h != nil { needsDisplay = true }
        hover = h
        if studio?.mode == .both { studio?.preview(h?.target) }
        art.options.hover = h?.target
        (h == nil ? NSCursor.openHand : NSCursor.pointingHand).set()
    }
    override func mouseExited(with event: NSEvent) {
        hover = nil
        art.options.hover = nil
        studio?.preview(nil)
        NSCursor.arrow.set()
        needsDisplay = true
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        activate()
        dragged = false
        start = local(event)
        orbit =
            pcb && (art.pose.angled != event.modifierFlags.contains(.option)) && !event.modifierFlags.contains(.shift)
        NSCursor.closedHand.set()
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let delta = local(event) - start
        guard dragged || delta.length > 2 else { return }
        dragged = true
        let q = local(event)
        art.pose.drag(from: start, to: q, in: bounds, rotating: orbit, space: spaceHeld)
        self.start = q
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        NSCursor.openHand.set()
        defer {
            dragged = false
            start = nil
        }
        lens.pose = art.pose
        guard !dragged && !spaceHeld else { return }
        let p = local(event)
        if let h = art.hit(p) {
            if let file = h.link {
                studio?.follow(file)
                return
            }
            let target = event.modifierFlags.contains(.option) ? (h.alternate ?? h.target) : h.target
            studio?.select(target, zoom: event.clickCount >= 2)
        } else if event.clickCount >= 2 {
            var pose = art.pose
            pose.magnify(2, at: p, center: bounds.center)
            lens.move(pose)
        } else {
            studio?.clear()
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        studio?.lastBoard = pcb
        let hit = art.hit(local(event))
        targetMenu = hit
        let menu = NSMenu()
        func item(_ title: String, _ tag: Int) {
            let i = menu.addItem(withTitle: title, action: #selector(menuAction(_:)), keyEquivalent: "")
            i.tag = tag
            i.target = self
        }
        if let hit, let target = hit.target {
            item("Focus on \(target.name)", 0)
            if let alternate = hit.alternate { item("Inspect \(alternate.name)", 1) }
            item("Copy \(target.name)", 2)
            menu.addItem(.separator())
        }
        item("Zoom to Fit", 3)
        if pcb {
            item("Top View", 4)
            item("Bottom View", 5)
            item(art.pose.angled ? "Collapse Stack" : "Explode Layers", 6)
            item(art.options.bodies ? "Hide Components" : "Show Components", 7)
        }
        item("Copy View", 8)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc func menuAction(_ sender: NSMenuItem) {
        guard let studio else { return }
        switch sender.tag {
        case 0: studio.select(targetMenu?.target, zoom: true)
        case 1: studio.select(targetMenu?.alternate)
        case 2:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(targetMenu?.target?.name ?? "", forType: .string)
        case 3: lens.fit()
        case 4: studio.top()
        case 5: studio.top(true)
        case 6: studio.stack()
        case 7: studio.options.bodies.toggle()
        default: studio.export(.png, copy: true)
        }
    }
    override func scrollWheel(with event: NSEvent) {
        activate()
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
            art.pose.pan = art.pose.pan + CGPoint(event.scrollingDeltaX, event.scrollingDeltaY)
        } else {
            let dy = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.009 : 0.12)
            art.pose.magnify(exp(dy), at: local(event), center: bounds.center)
        }
        lens.pose = art.pose
    }
    override func magnify(with event: NSEvent) {
        activate()
        art.pose.magnify(1 + event.magnification, at: local(event), center: bounds.center)
        lens.pose = art.pose
    }
    override func smartMagnify(with event: NSEvent) {
        if art.pose.zoom > 1.05 {
            lens.fit()
        } else {
            var p = art.pose
            p.magnify(3, at: local(event), center: bounds.center)
            lens.move(p)
        }
    }
    override func rotate(with event: NSEvent) {
        guard pcb else { return }
        activate()
        art.pose.roll(-CGFloat(event.rotation) * CGFloat.pi / 180)
        lens.pose = art.pose
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49 where event.modifierFlags.intersection([.command, .control, .option]).isEmpty: spaceHeld = true
        case 36, 76: studio?.focus()
        case 53:
            studio?.dismissSearch()
            studio?.clear()
        case 123, 124, 125, 126:
            if pcb && event.modifierFlags.contains(.option) {
                let delta: Double = .pi / 18
                art.pose.nudge(
                    dx: event.keyCode == 123 ? -delta : (event.keyCode == 124 ? delta : 0),
                    dy: event.keyCode == 126 ? -delta : (event.keyCode == 125 ? delta : 0))
                lens.move(art.pose, animated: false)
                return
            }
            if event.keyCode >= 125, studio?.catalog != nil, studio?.sidebar != .detailOnly {
                studio?.stepCatalog(event.keyCode == 125 ? 1 : -1)
                return
            }
            let d: [UInt16: CGPoint] = [
                123: CGPoint(40, 0), 124: CGPoint(-40, 0), 125: CGPoint(0, -40), 126: CGPoint(0, 40),
            ]
            activate()
            art.pose.pan = art.pose.pan + (d[event.keyCode] ?? .zero)
            lens.pose = art.pose
        default: super.keyDown(with: event)
        }
    }
}

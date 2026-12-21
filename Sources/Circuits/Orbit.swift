import CoreGraphics
import Foundation
import SwiftUI
import simd

// Orthographic object rotation. Screen x points right, y down, z toward the eye.
// The stack is always ordered in model space with +z on the front copper.
struct Pose: Equatable {
    var zoom: CGFloat
    var pan: CGPoint
    var rotation: simd_quatd
    var gap: CGFloat
    var stackMode: Bool
    // Preserve the apparent size of the board while the user is holding it.
    var fitRotation: simd_quatd?
    init(
        zoom: CGFloat = 1, pan: CGPoint = .zero, yaw: CGFloat = 0, tilt: CGFloat = 0, gap: CGFloat = 0,
        flipped: Bool = false
    ) {
        self.zoom = zoom
        self.pan = pan
        self.gap = gap
        self.stackMode = tilt != 0 || gap != 0
        let r = simd_quatd(angle: Double(tilt), axis: [1, 0, 0]) * simd_quatd(angle: Double(yaw), axis: [0, 0, 1])
        self.rotation = flipped ? r * simd_quatd(angle: Double.pi, axis: [0, 1, 0]) : r
    }
    var angled: Bool { stackMode }
    var flipped: Bool { rotation.act([0, 0, 1]).z < 0 }
    var facing: CGFloat { CGFloat(rotation.act([0, 0, 1]).z) }
    mutating func roll(_ radians: CGFloat) {
        if fitRotation == nil { fitRotation = rotation }
        rotation = simd_normalize(simd_quatd(angle: Double(radians), axis: [0, 0, 1]) * rotation)
    }
    // Integrate the tangent motion in screen coordinates. The outer rim adds
    // roll, and the unbounded continuation lets a single drag pass either pole.
    mutating func orbit(from p: CGPoint, to q: CGPoint, in frame: CGRect) {
        guard p != q, frame.width > 0, frame.height > 0 else { return }
        if fitRotation == nil { fitRotation = rotation }
        stackMode = true
        let radius = max(110, min(frame.width, frame.height) * 0.49)
        let count = max(1, Int(ceil((q - p).length / 10)))
        let step = (q - p) * (1 / CGFloat(count))
        for i in 0..<count {
            let local = (p + step * (CGFloat(i) + 0.5) - (frame.center + pan)) * (1 / radius)
            let x = Double(local.x)
            let y = Double(local.y)
            let dx = Double(step.x / radius)
            let dy = Double(step.y / radius)
            let r2 = x * x + y * y
            let z = sqrt(max(0.16, 1 - r2))
            let spin = (x * dy - y * dx) / max(1, r2)
            let omega = SIMD3<Double>(-(dy - x * spin) / z, (dx + y * spin) / z, spin)
            let angle = simd_length(omega)
            if angle > 0 {
                rotation = simd_normalize(simd_quatd(angle: angle, axis: omega / angle) * rotation)
            }
        }
    }
    mutating func drag(from p: CGPoint, to q: CGPoint, in frame: CGRect, rotating: Bool, space: Bool) {
        if rotating && !space { orbit(from: p, to: q, in: frame) } else { pan = pan + (q - p) }
    }
    mutating func nudge(dx: Double, dy: Double) {
        if fitRotation == nil { fitRotation = rotation }
        stackMode = true
        rotation = simd_normalize(
            simd_quatd(angle: dx, axis: [0, 1, 0]) * simd_quatd(angle: -dy, axis: [1, 0, 0]) * rotation)
    }
    func interpolated(to b: Self, fraction t: CGFloat) -> Self {
        if t >= 1 { return b }
        if t <= 0 { return self }
        var p = self
        p.zoom += (b.zoom - zoom) * t
        p.pan = pan + (b.pan - pan) * t
        p.rotation = simd_slerp(rotation, b.rotation, Double(t))
        p.fitRotation = simd_slerp(fitRotation ?? rotation, b.fitRotation ?? b.rotation, Double(t))
        p.gap += (b.gap - gap) * t
        p.stackMode = stackMode || b.stackMode
        return p
    }
    mutating func magnify(_ factor: CGFloat, at p: CGPoint, center: CGPoint) {
        let new = max(0.15, min(120, zoom * factor))
        pan = (p - center) + (pan - (p - center)) * (new / zoom)
        zoom = new
    }
}

struct Projection {
    let box, viewport: CGRect
    var pose: Pose
    let layers: [String]
    let scale: CGFloat
    let span: CGFloat
    private let depths: [CGFloat]
    let xAxis, yAxis, normal: SIMD3<Double>
    let offset: CGFloat
    var center: CGPoint { viewport.center + pose.pan }
    var edgeOn: Bool { abs(normal.z) < 0.00008 }
    init(
        _ rect: CGRect, in frame: CGRect, _ pose: Pose, layers: [String] = [], thickness: CGFloat = 0.8,
        fractions: [CGFloat] = [], extent: CGFloat? = nil, front: CGFloat = 0, back: CGFloat = 0
    ) {
        box = rect
        viewport = frame
        self.pose = pose
        self.layers = layers
        let count = CGFloat(max(0, layers.count - 1))
        span =
            count > 0 && pose.angled
            ? (extent ?? (max(0.001, thickness) + max(rect.width, rect.height) * max(0, pose.gap))) : 0
        depths = fractions.count == layers.count ? fractions : layers.indices.map { CGFloat($0) / max(count, 1) }
        offset = (front - back) / 2
        xAxis = pose.rotation.act([1, 0, 0])
        yAxis = pose.rotation.act([0, 1, 0])
        normal = pose.rotation.act([0, 0, 1])
        let basis = pose.fitRotation ?? pose.rotation
        let u = simd_abs(basis.act([1, 0, 0])) * Double(rect.width)
        let v = simd_abs(basis.act([0, 1, 0])) * Double(rect.height)
        let w = simd_abs(basis.act([0, 0, 1])) * Double(span + front + back)
        let size = u + v + w
        let padding: CGFloat = layers.isEmpty ? 0.94 : 0.90
        scale = max(
            0.000001,
            min(frame.width / max(0.001, CGFloat(size.x)), frame.height / max(0.001, CGFloat(size.y))) * padding
                * pose.zoom)
    }
    func z(_ name: String) -> CGFloat {
        guard let i = layers.firstIndex(of: name) else { return 0 }
        return (0.5 - depths[i]) * span
    }
    func transform(_ z: CGFloat = 0) -> CGAffineTransform {
        let t = CGAffineTransform(
            a: CGFloat(xAxis.x) * scale, b: CGFloat(xAxis.y) * scale,
            c: CGFloat(yAxis.x) * scale, d: CGFloat(yAxis.y) * scale,
            tx: center.x + CGFloat(normal.x) * (z - offset) * scale,
            ty: center.y + CGFloat(normal.y) * (z - offset) * scale)
        return t.translatedBy(x: -box.midX, y: -box.midY)
    }
    func depth(_ point: CGPoint, _ z: CGFloat) -> CGFloat {
        let p = point - box.center
        return p.x * CGFloat(xAxis.z) + p.y * CGFloat(yAxis.z) + z * CGFloat(normal.z)
    }
    func focus(_ rect: CGRect, layer: String?, includeStack: Bool = false) -> Pose {
        guard !rect.isNull else { return pose }
        var result = pose
        var size = rect.applying(transform())
        if includeStack {
            let spread = span * scale
            size.size.width += spread * abs(CGFloat(normal.x))
            size.size.height += spread * abs(CGFloat(normal.y))
        }
        let ratio = min(viewport.width / max(size.width, 1), viewport.height / max(size.height, 1))
        result.zoom = min(35, max(1, pose.zoom * ratio * 0.72))
        let delta = result.zoom == 1 ? CGPoint.zero : rect.center.applying(transform(z(layer ?? ""))) - center
        result.pan = delta * (-result.zoom / pose.zoom)
        return result
    }
    var frontFirst: [String] { pose.flipped ? layers.reversed() : layers }
}

private typealias StackState<T> = SwiftUI.State<T>

/// Stack separation is added to the manufactured thickness, never subtracted.
struct StackControl: View {
    let board: Board
    @Binding var extra: CGFloat
    @Binding var thickness: CGFloat?
    @StackState private var editing = false
    @StackState private var draft = ""
    private var span: CGFloat { board.depth(override: thickness, extra: extra) }
    private var minimum: CGFloat { thickness ?? board.physicalThickness }
    private var custom: CGFloat? {
        let s = draft.trimmed.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(s), value.isFinite, value >= 0.001, value <= 100 else { return nil }
        return CGFloat(value)
    }
    var body: some View {
        HStack(spacing: 8) {
            Button {
                extra = 0
            } label: {
                Image(systemName: "square.3.layers.3d.down.left")
                    .frame(minWidth: 20, minHeight: 26)
            }.buttonStyle(.plain).accessibilityLabel("Actual board thickness")
                .help("Close layers to \(minimum.nice) mm")
            Slider(value: $extra, in: 0...1.4)
                .frame(minWidth: 52, idealWidth: 130, maxWidth: 166)
                .accessibilityLabel("Layer spacing")
                .accessibilityValue("\(span.nice) millimetres total, \(minimum.nice) millimetres at minimum")
                .help("Separate copper layers")
            Button {
                draft = minimum.nice
                editing = true
            } label: {
                HStack(spacing: 4) {
                    Text("\(span.nice) mm").monospacedDigit().fixedSize()
                    Image(systemName: "chevron.down").font(.caption2)
                }.frame(minHeight: 26)
            }.buttonStyle(.plain)
                .help("Stack height and board thickness")
                .accessibilityLabel("Stack height, \(span.nice) millimetres. Set thickness.")
                .popover(isPresented: $editing) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Board thickness").font(.headline)
                        Text("\(board.thicknessSource) · \(board.physicalThickness.nice) mm").foregroundStyle(
                            .secondary)
                        HStack {
                            TextField("Thickness", text: $draft)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { apply() }
                            Text("mm")
                        }
                        Text(
                            custom == nil
                                ? "Enter a value from 0.001 to 100 mm."
                                : "Sets the minimum for this view only. The KiCad file stays unchanged."
                        )
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Reset") {
                                thickness = nil
                                extra = 0
                                editing = false
                            }
                            Spacer()
                            Button("Apply") { apply() }.buttonStyle(.borderedProminent).disabled(custom == nil)
                        }
                    }.padding(18).frame(width: 266).presentationCompactAdaptation(.popover)
                }
        }
    }
    private func apply() {
        guard let custom else { return }
        thickness = custom
        extra = 0
        editing = false
    }
}

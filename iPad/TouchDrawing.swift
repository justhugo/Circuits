import SwiftUI
import UIKit

struct TouchDrawing: UIViewRepresentable {
    var art: ArtworkView
    @Binding var pose: Pose
    var pick: (Hit?) -> Void
    func makeUIView(context: Context) -> TouchSurface { TouchSurface(self) }
    func updateUIView(_ view: TouchSurface, context: Context) {
        view.drawing = self
        view.setNeedsDisplay()
    }
}
final class TouchSurface: UIView, UIGestureRecognizerDelegate {
    var drawing: TouchDrawing
    private var fingers = 0
    private var anchor = CGPoint.zero
    init(_ drawing: TouchDrawing) {
        self.drawing = drawing
        super.init(frame: .zero)
        contentMode = .redraw
        isMultipleTouchEnabled = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(selectPoint))
        let double = UITapGestureRecognizer(target: self, action: #selector(focusPoint))
        double.numberOfTapsRequired = 2
        tap.require(toFail: double)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinchView))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(moveView))
        let roll = UIRotationGestureRecognizer(target: self, action: #selector(rollView))
        for g in [tap, double, pinch, pan, roll] as [UIGestureRecognizer] {
            addGestureRecognizer(g)
            g.delegate = self
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        !(gestureRecognizer is UITapGestureRecognizer || other is UITapGestureRecognizer)
    }
    var art: ArtworkView {
        var result = drawing.art
        result.pose = drawing.pose
        result.frame = bounds
        return result
    }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        art.draw(ctx)
    }
    @objc private func selectPoint(_ g: UITapGestureRecognizer) { drawing.pick(art.hit(g.location(in: self))) }
    @objc private func focusPoint(_ g: UITapGestureRecognizer) {
        var p = drawing.pose
        if p.zoom > 1.1 {
            p.zoom = 1
            p.pan = .zero
            p.fitRotation = nil
        } else {
            p.magnify(3, at: g.location(in: self), center: bounds.center)
        }
        drawing.pose = p
    }
    @objc private func pinchView(_ g: UIPinchGestureRecognizer) {
        guard g.state == .changed else { return }
        drawing.pose.magnify(g.scale, at: g.location(in: self), center: bounds.center)
        g.scale = 1
    }
    @objc private func rollView(_ g: UIRotationGestureRecognizer) {
        guard g.state == .changed, drawing.art.board != nil else { return }
        drawing.pose.roll(g.rotation)
        g.rotation = 0
    }
    @objc private func moveView(_ g: UIPanGestureRecognizer) {
        let q = g.location(in: self)
        defer {
            anchor = q
            fingers = g.numberOfTouches
        }
        guard g.state == .changed, fingers > 0, fingers == g.numberOfTouches else { return }
        drawing.pose.drag(
            from: anchor, to: q, in: bounds, rotating: drawing.art.board != nil && drawing.pose.angled,
            space: fingers > 1)
    }
}

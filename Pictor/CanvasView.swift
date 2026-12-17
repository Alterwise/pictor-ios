import PictorCore
import PictorRender
import SwiftUI
import UIKit

/// 画布：按比例铺进视图，单指拖动交给共用的 CanvasController（和 Mac 版同一套新建、选中、拖动、改大小逻辑），
/// 双指缩放和平移。
final class CanvasUIView: UIView, UIGestureRecognizerDelegate {
    let controller: CanvasController
    /// 取色模式：手指按下去不画标注，改成取色。
    var eyedropper: Eyedropper?
    var onPick: ((RGB8) -> Void)?
    private var finger: CGPoint?

    /// 在「刚好铺满」的基础上放大几倍，和放大后挪了多少（视图里的点）。
    private var zoom: CGFloat = 1
    private var pan: CGPoint = .zero
    private var framedSize: CGSize?

    /// 单指的这一下：先记着，等手指动了或抬起来才交给画布。第二根手指落下来就作废，免得双指缩放时多画一笔。
    private enum Stroke {
        case idle
        case pending(CGPoint, taps: Int)
        case drawing
        /// 这一轮手指全抬起来之前不再画。
        case ignored
    }
    private var stroke: Stroke = .idle

    init(controller: CanvasController) {
        self.controller = controller
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true
        contentMode = .redraw
        clipsToBounds = true
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        let drag = UIPanGestureRecognizer(target: self, action: #selector(panned))
        drag.minimumNumberOfTouches = 2
        drag.maximumNumberOfTouches = 2
        drag.allowedScrollTypesMask = .all
        for recognizer in [pinch, drag] as [UIGestureRecognizer] {
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - 位置和缩放

    private var area: CGRect { bounds.insetBy(dx: 12, dy: 12) }

    /// 整张图刚好放进视图的缩放。
    private var fitScale: CGFloat {
        let canvas = controller.document.canvasSize
        guard canvas.width > 0, canvas.height > 0, area.width > 0, area.height > 0 else { return 1 }
        return min(area.width / canvas.width, area.height / canvas.height)
    }

    /// 画布在视图里的位置和缩放（画布的点 → 视图的点）。
    private var layout: (origin: CGPoint, scale: CGFloat) {
        let canvas = controller.document.canvasSize
        let scale = fitScale * zoom
        return (CGPoint(x: area.midX - canvas.width * scale / 2 + pan.x,
                        y: area.midY - canvas.height * scale / 2 + pan.y), scale)
    }

    private var maxZoom: CGFloat { max(8, widthZoom * 4) }

    /// 放大到和视图一样宽要几倍（长图一开始就用这个）。
    private var widthZoom: CGFloat {
        let canvas = controller.document.canvasSize
        guard canvas.width > 0, fitScale > 0 else { return 1 }
        return max(1, area.width / (canvas.width * fitScale))
    }

    /// 图比视图大的方向，边不许拖进视图里；比视图小的方向居中。
    private func clampPan() {
        let canvas = controller.document.canvasSize
        let scale = fitScale * zoom
        let x = max(0, (canvas.width * scale - area.width) / 2), y = max(0, (canvas.height * scale - area.height) / 2)
        pan = CGPoint(x: min(max(pan.x, -x), x), y: min(max(pan.y, -y), y))
    }

    /// 画布大小变了（第一次显示、裁剪、撤销裁剪）就重新摆：普通的图整张放下，长图按宽度铺满、从顶上开始看。
    private func reframeIfNeeded() {
        let canvas = controller.document.canvasSize
        guard framedSize != canvas, area.width > 0, area.height > 0 else { return }
        framedSize = canvas
        zoom = 1
        pan = .zero
        if canvas.width * fitScale < area.width * 0.4 {
            zoom = widthZoom
            pan.y = .greatestFiniteMagnitude
            clampPan()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        reframeIfNeeded()
        clampPan()
        setNeedsDisplay()
    }

    func refresh() {
        reframeIfNeeded()
        setNeedsDisplay()
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        let focus = recognizer.location(in: self)
        let before = layout
        zoom = min(max(1, zoom * recognizer.scale), maxZoom)
        recognizer.scale = 1
        // 手指中间的那一点缩放前后停在原处。
        let canvasPoint = CGPoint(x: (focus.x - before.origin.x) / before.scale, y: (focus.y - before.origin.y) / before.scale)
        let after = layout
        pan.x += focus.x - (after.origin.x + canvasPoint.x * after.scale)
        pan.y += focus.y - (after.origin.y + canvasPoint.y * after.scale)
        clampPan()
        setNeedsDisplay()
    }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        let move = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        pan.x += move.x
        pan.y += move.y
        clampPan()
        setNeedsDisplay()
    }

    func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }

    // MARK: - 画

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let (origin, scale) = layout
        // 手指大约 22 点宽；选中框、控制点在屏幕上保持正常大小，不跟着画布缩小。
        controller.handleReach = 22 / scale
        controller.hitSlop = 10 / scale
        controller.chromeScale = 1.2 / scale
        let canvas = CGRect(origin: origin, size: CGSize(width: controller.document.canvasSize.width * scale,
                                                         height: controller.document.canvasSize.height * scale))
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 10, color: UIColor.black.withAlphaComponent(0.25).cgColor)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(canvas)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.clip(to: canvas)
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: scale, y: scale)
        AnnotationRenderer.drawBase(controller.model, in: ctx)
        controller.draw(in: ctx)
        ctx.restoreGState()
        if let eyedropper, let finger { eyedropper.drawLoupe(at: finger, in: bounds, ctx: ctx) }
    }

    /// 取色：手指在哪，放大镜就跟到哪。
    private func pick(_ touch: UITouch?, ended: Bool) {
        guard let eyedropper else { return }
        if let touch {
            finger = touch.location(in: self)
            eyedropper.point = canvasPoint(finger!)
        }
        if ended {
            if let color = eyedropper.color, touch != nil { onPick?(color) }
            finger = nil
            eyedropper.point = nil
        }
        setNeedsDisplay()
    }

    // MARK: - 手指

    private func canvasPoint(_ p: CGPoint) -> CGPoint {
        let (origin, scale) = layout
        return CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
    }

    private func fingers(_ event: UIEvent?) -> Int {
        event?.touches(for: self)?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? 0
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        if eyedropper != nil {
            if fingers(event) == 1 { pick(touch, ended: false) } else { pick(nil, ended: true) }
            return
        }
        if case .idle = stroke, fingers(event) == 1 {
            stroke = .pending(touch.location(in: self), taps: touch.tapCount)
            return
        }
        if case .drawing = stroke { _ = controller.cancelInteraction() }
        stroke = .ignored
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        if eyedropper != nil {
            if finger != nil, fingers(event) == 1 { pick(touch, ended: false) }
            return
        }
        if case let .pending(start, taps) = stroke {
            let p = touch.location(in: self)
            guard hypot(p.x - start.x, p.y - start.y) > 2 else { return }
            begin(at: start, taps: taps)
        }
        guard case .drawing = stroke else { return }
        for t in event?.coalescedTouches(for: touch) ?? [touch] {
            controller.mouseDragged(to: canvasPoint(t.location(in: self)), shift: false)
        }
        setNeedsDisplay()
    }

    private func begin(at start: CGPoint, taps: Int) {
        stroke = .drawing
        _ = controller.mouseDown(at: canvasPoint(start), clickCount: taps, shift: false)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if eyedropper != nil {
            if finger != nil { pick(touches.first, ended: true) }
            return
        }
        if let touch = touches.first {
            if case let .pending(start, taps) = stroke { begin(at: start, taps: taps) }
            if case .drawing = stroke { controller.mouseUp(at: canvasPoint(touch.location(in: self)), shift: false) }
        }
        if case .ignored = stroke, fingers(event) > 0 { return }
        stroke = .idle
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if eyedropper != nil {
            pick(nil, ended: true)
            return
        }
        if case .drawing = stroke { _ = controller.cancelInteraction() }
        stroke = fingers(event) > 0 ? .ignored : .idle
        setNeedsDisplay()
    }
}

struct CanvasView: UIViewRepresentable {
    let controller: CanvasController
    let revision: Int
    var eyedropper: Eyedropper?
    var onPick: ((RGB8) -> Void)?

    func makeUIView(context: Context) -> CanvasUIView { CanvasUIView(controller: controller) }
    func updateUIView(_ view: CanvasUIView, context: Context) {
        view.eyedropper = eyedropper
        view.onPick = onPick
        view.refresh()
    }
}

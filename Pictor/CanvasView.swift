import PictorCore
import PictorRender
import SwiftUI
import UIKit

/// 画布：按比例铺进视图，手指拖动交给共用的 CanvasController（和 Mac 版同一套新建、选中、拖动、改大小逻辑）。
final class CanvasUIView: UIView {
    let controller: CanvasController

    init(controller: CanvasController) {
        self.controller = controller
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 画布在视图里的位置和缩放（点 → 视图点）。
    private var fit: (origin: CGPoint, scale: CGFloat) {
        let canvas = controller.document.canvasSize
        let area = bounds.insetBy(dx: 12, dy: 12)
        guard canvas.width > 0, canvas.height > 0, area.width > 0, area.height > 0 else { return (.zero, 1) }
        let scale = min(area.width / canvas.width, area.height / canvas.height)
        return (CGPoint(x: area.midX - canvas.width * scale / 2, y: area.midY - canvas.height * scale / 2), scale)
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let (origin, scale) = fit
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
    }

    private func point(_ touch: UITouch) -> CGPoint {
        let (origin, scale) = fit
        let p = touch.location(in: self)
        return CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        _ = controller.mouseDown(at: point(touch), clickCount: touch.tapCount, shift: false)
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let points = event?.coalescedTouches(for: touch) ?? [touch]
        for t in points { controller.mouseDragged(to: point(t), shift: false) }
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        controller.mouseUp(at: point(touch), shift: false)
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        _ = controller.cancelInteraction()
        setNeedsDisplay()
    }
}

struct CanvasView: UIViewRepresentable {
    let controller: CanvasController
    let revision: Int

    func makeUIView(context: Context) -> CanvasUIView { CanvasUIView(controller: controller) }
    func updateUIView(_ view: CanvasUIView, context: Context) { view.setNeedsDisplay() }
}

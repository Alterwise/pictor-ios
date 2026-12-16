import CoreGraphics
import Foundation
import PictorCore
import Testing

/// 点 p 在箭头方向上走了多远（从起点算），离轴线多远（左正右负）。
private func local(_ p: CGPoint, from a: CGPoint, to b: CGPoint) -> (along: CGFloat, across: CGFloat) {
    let length = hypot(b.x - a.x, b.y - a.y)
    let ux = (b.x - a.x) / length, uy = (b.y - a.y) / length
    let dx = p.x - a.x, dy = p.y - a.y
    return (dx * ux + dy * uy, dx * -uy + dy * ux)
}

struct ArrowGeometryTests {
    let a = CGPoint(x: 10, y: 20)
    let b = CGPoint(x: 310, y: 180)

    @Test func outlineStartsAtTheTipAndIsSymmetric() {
        let arrow = ArrowGeometry(from: a, to: b, lineWidth: 4)
        let points = arrow.outline
        #expect(points.count == 7)
        #expect(hypot(points[0].x - b.x, points[0].y - b.y) < 0.001)
        // 尖 → 右翼 → 右颈 → 右尾 → 左尾 → 左颈 → 左翼：左右成对、沿轴的位置一样、离轴一样远
        for (right, left) in [(1, 6), (2, 5), (3, 4)] {
            let r = local(points[right], from: a, to: b), l = local(points[left], from: a, to: b)
            #expect(abs(r.along - l.along) < 0.001)
            #expect(abs(r.across + l.across) < 0.001)
        }
    }

    @Test func widthsMatchTheParameters() {
        let arrow = ArrowGeometry(from: a, to: b, lineWidth: 4)
        let points = arrow.outline.map { local($0, from: a, to: b) }
        #expect(abs(abs(points[1].across) * 2 - arrow.headWidth) < 0.001)
        #expect(abs(abs(points[2].across) * 2 - arrow.neckWidth) < 0.001)
        #expect(abs(abs(points[3].across) * 2 - arrow.tailWidth) < 0.001)
        #expect(abs(points[3].along) < 0.001)
        #expect(abs(points[1].along - (arrow.length - arrow.headLength)) < 0.001)
        // 颈在两翼前面：两翼往后掠
        #expect(points[2].along > points[1].along)
        #expect(points[2].along < arrow.length)
    }

    @Test func shaftGetsThickerTowardsTheHead() {
        let arrow = ArrowGeometry(from: a, to: b, lineWidth: 4)
        #expect(arrow.tailWidth < arrow.neckWidth)
        #expect(arrow.neckWidth < arrow.headWidth)
        let neck = arrow.length - arrow.headLength * ArrowGeometry.neckRatio
        var last: CGFloat = 0
        for step in 0...10 {
            let width = arrow.width(at: neck * CGFloat(step) / 10)
            #expect(width >= last)
            last = width
        }
    }

    @Test func thickerLevelsScaleTheWholeArrow() {
        let levels = ArrowGeometry.levels
        #expect(levels.count == 5)
        #expect(levels == levels.sorted())
        let arrows = levels.map { ArrowGeometry(from: a, to: b, lineWidth: $0) }
        for (thin, thick) in zip(arrows, arrows.dropFirst()) {
            #expect(thick.headLength > thin.headLength)
            #expect(thick.headWidth > thin.headWidth)
            #expect(thick.neckWidth > thin.neckWidth)
            #expect(thick.tailWidth >= thin.tailWidth)
        }
    }

    @Test func shortArrowsShrinkTheirHeadInsteadOfFolding() {
        let full = ArrowGeometry(from: .zero, to: CGPoint(x: 400, y: 0), lineWidth: 8)
        let short = ArrowGeometry(from: .zero, to: CGPoint(x: 20, y: 0), lineWidth: 8)
        #expect(short.headLength <= short.length / 2 + 0.001)
        // 头、颈按同一比例缩小，形状比例不变
        #expect(abs(short.headWidth / short.headLength - full.headWidth / full.headLength) < 0.001)
        #expect(abs(short.neckWidth / short.headWidth - full.neckWidth / full.headWidth) < 0.001)
        #expect(short.tailWidth >= 0.5)
        // 每个点都在尾和尖之间，没有翻到尾巴后面
        for p in short.outline {
            #expect(p.x >= -0.001 && p.x <= 20.001)
        }
    }

    @Test func zeroLengthDrawsNothing() {
        let arrow = ArrowGeometry(from: a, to: a, lineWidth: 4)
        #expect(arrow.outline.isEmpty)
        #expect(!arrow.contains(a, tolerance: 4))
    }

    @Test func hitTestFollowsTheShape() {
        let arrow = ArrowGeometry(from: .zero, to: CGPoint(x: 200, y: 0), lineWidth: 4)
        #expect(arrow.contains(CGPoint(x: 100, y: 0), tolerance: 0))
        // 头那块宽：离轴 headWidth/2 - 1 也算点中
        let barb = 200 - arrow.headLength * 0.9
        #expect(arrow.contains(CGPoint(x: barb, y: arrow.headWidth / 2 - 2), tolerance: 0))
        // 线身尾部细：同样离轴那么远就点不中，除非容差够大
        #expect(!arrow.contains(CGPoint(x: 5, y: arrow.headWidth / 2 - 2), tolerance: 0))
        #expect(arrow.contains(CGPoint(x: 5, y: 4), tolerance: 4))
        #expect(!arrow.contains(CGPoint(x: 260, y: 0), tolerance: 4))
    }

    @Test func boundsCoverTheHead() {
        let arrow = ArrowGeometry(from: .zero, to: CGPoint(x: 200, y: 0), lineWidth: 6)
        #expect(arrow.bounds.minY <= -arrow.headWidth / 2 + 0.001)
        #expect(arrow.bounds.maxY >= arrow.headWidth / 2 - 0.001)
        #expect(arrow.bounds.maxX >= 200 - 0.001)
    }

    @Test func annotationHitTestUsesTheTaperedShape() {
        var doc = AnnotationDocument(canvasSize: CGSize(width: 400, height: 300))
        let style = AnnotationStyle(color: .red, lineWidth: 6, fontSize: 16)
        let id = doc.add(.arrow(from: CGPoint(x: 20, y: 150), to: CGPoint(x: 320, y: 150)), style: style)
        let arrow = ArrowGeometry(from: CGPoint(x: 20, y: 150), to: CGPoint(x: 320, y: 150), lineWidth: 6)
        // 点在头的一翼上（离轴很远，原来按线宽算点不中）
        let onBarb = CGPoint(x: 320 - arrow.headLength * 0.95, y: 150 + arrow.headWidth / 2 - 2)
        #expect(doc.hitTest(onBarb, tolerance: 1) == id)
    }
}

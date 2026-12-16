import CoreGraphics
import Testing
@testable import PictorCore

/// 标注文档：增删改、撤销重做、序号、裁剪、选中命中、测量数值。坐标都是选区里的点（左上原点）。
struct AnnotationDocumentTests {
    let red = AnnotationStyle(color: .red, lineWidth: 4, fontSize: 20)

    func makeDocument() -> AnnotationDocument {
        AnnotationDocument(canvasSize: CGSize(width: 800, height: 600))
    }

    @Test func addedItemsKeepTheirOrder() {
        var doc = makeDocument()
        let a = doc.add(.rectangle(CGRect(x: 10, y: 10, width: 100, height: 50)), style: red)
        let b = doc.add(.arrow(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 50, y: 50)), style: red)
        #expect(doc.items.map(\.id) == [a, b])
    }

    @Test func undoAndRedoWalkBackAndForth() {
        var doc = makeDocument()
        let a = doc.add(.rectangle(CGRect(x: 10, y: 10, width: 100, height: 50)), style: red)
        doc.move(a, by: CGVector(dx: 5, dy: 5))
        #expect(doc.items.first?.shape == .rectangle(CGRect(x: 15, y: 15, width: 100, height: 50)))
        doc.undo()
        #expect(doc.items.first?.shape == .rectangle(CGRect(x: 10, y: 10, width: 100, height: 50)))
        doc.undo()
        #expect(doc.items.isEmpty)
        #expect(!doc.canUndo)
        doc.redo()
        doc.redo()
        #expect(doc.items.first?.shape == .rectangle(CGRect(x: 15, y: 15, width: 100, height: 50)))
        #expect(!doc.canRedo)
    }

    @Test func aNewChangeAfterUndoDropsTheRedoHistory() {
        var doc = makeDocument()
        _ = doc.add(.rectangle(CGRect(x: 0, y: 0, width: 10, height: 10)), style: red)
        doc.undo()
        _ = doc.add(.ellipse(CGRect(x: 0, y: 0, width: 10, height: 10)), style: red)
        #expect(!doc.canRedo)
        #expect(doc.items.count == 1)
    }

    @Test func countersNumberThemselvesAndRenumberAfterDelete() {
        var doc = makeDocument()
        let one = doc.add(.counter(center: CGPoint(x: 10, y: 10), number: 0), style: red)
        _ = doc.add(.rectangle(CGRect(x: 0, y: 0, width: 5, height: 5)), style: red)
        let two = doc.add(.counter(center: CGPoint(x: 20, y: 20), number: 0), style: red)
        let three = doc.add(.counter(center: CGPoint(x: 30, y: 30), number: 0), style: red)
        #expect(numbers(doc) == [1, 2, 3])
        #expect(doc.nextCounterNumber == 4)
        doc.remove(two)
        #expect(numbers(doc) == [1, 2])
        #expect(doc.item(three)?.shape == .counter(center: CGPoint(x: 30, y: 30), number: 2))
        doc.undo()
        #expect(numbers(doc) == [1, 2, 3])
        _ = one
    }

    private func numbers(_ doc: AnnotationDocument) -> [Int] {
        doc.items.compactMap { if case let .counter(_, n) = $0.shape { return n } else { return nil } }
    }

    @Test func updatingTextToEmptyRemovesIt() {
        var doc = makeDocument()
        let id = doc.add(.text(origin: CGPoint(x: 10, y: 10), string: "hi", size: CGSize(width: 20, height: 24)), style: red)
        doc.update(id, shape: .text(origin: CGPoint(x: 10, y: 10), string: "", size: .zero))
        #expect(doc.items.isEmpty)
    }

    @Test func styleChangesAreUndoable() {
        var doc = makeDocument()
        let id = doc.add(.line(from: .zero, to: CGPoint(x: 10, y: 0)), style: red)
        let blue = AnnotationStyle(color: RGBA(r: 0, g: 0, b: 1, a: 1), lineWidth: 8, fontSize: 20)
        doc.setStyle(id, style: blue)
        #expect(doc.item(id)?.style == blue)
        doc.undo()
        #expect(doc.item(id)?.style == red)
    }

    @Test func cropShrinksTheCanvasAndShiftsItems() {
        var doc = makeDocument()
        let id = doc.add(.rectangle(CGRect(x: 110, y: 120, width: 50, height: 50)), style: red)
        let pen = doc.add(.pen([CGPoint(x: 100, y: 100), CGPoint(x: 150, y: 160)]), style: red)
        doc.crop(to: CGRect(x: 100, y: 100, width: 300, height: 200))
        #expect(doc.canvasSize == CGSize(width: 300, height: 200))
        #expect(doc.cropOrigin == CGPoint(x: 100, y: 100))
        #expect(doc.item(id)?.shape == .rectangle(CGRect(x: 10, y: 20, width: 50, height: 50)))
        #expect(doc.item(pen)?.shape == .pen([CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 60)]))
        // 第二次裁剪的偏移叠加在第一次上。
        doc.crop(to: CGRect(x: 10, y: 10, width: 100, height: 100))
        #expect(doc.cropOrigin == CGPoint(x: 110, y: 110))
        doc.undo()
        doc.undo()
        #expect(doc.canvasSize == CGSize(width: 800, height: 600))
        #expect(doc.cropOrigin == .zero)
        #expect(doc.item(id)?.shape == .rectangle(CGRect(x: 110, y: 120, width: 50, height: 50)))
    }

    @Test func cropIsKeptInsideTheCanvas() {
        var doc = makeDocument()
        doc.crop(to: CGRect(x: 700, y: 500, width: 300, height: 300))
        #expect(doc.canvasSize == CGSize(width: 100, height: 100))
        #expect(doc.cropOrigin == CGPoint(x: 700, y: 500))
    }

    @Test func hitTestFindsTheTopmostItem() {
        var doc = makeDocument()
        let back = doc.add(.mosaic(CGRect(x: 0, y: 0, width: 400, height: 400)), style: red)
        let arrow = doc.add(.arrow(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100)), style: red)
        #expect(doc.hitTest(CGPoint(x: 200, y: 103), tolerance: 4) == arrow)
        #expect(doc.hitTest(CGPoint(x: 200, y: 150), tolerance: 4) == back)
        #expect(doc.hitTest(CGPoint(x: 600, y: 500), tolerance: 4) == nil)
    }

    @Test func hitTestOnStrokesUsesDistanceToTheLine() {
        var doc = makeDocument()
        let pen = doc.add(.pen([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)]), style: red)
        #expect(doc.hitTest(CGPoint(x: 103, y: 50), tolerance: 2) == pen) // 线宽 4 的一半 + 2
        #expect(doc.hitTest(CGPoint(x: 50, y: 50), tolerance: 2) == nil)
    }

    @Test func hitTestOnCountersUsesTheCircle() {
        var doc = makeDocument()
        let id = doc.add(.counter(center: CGPoint(x: 100, y: 100), number: 0), style: red)
        let radius = AnnotationGeometry.counterRadius(for: red)
        #expect(doc.hitTest(CGPoint(x: 100 + radius - 1, y: 100), tolerance: 0) == id)
        #expect(doc.hitTest(CGPoint(x: 100 + radius + 3, y: 100), tolerance: 0) == nil)
    }

    @Test func hollowRectanglesAreHitOnlyNearTheirOutline() {
        var doc = makeDocument()
        let id = doc.add(.rectangle(CGRect(x: 100, y: 100, width: 200, height: 200)), style: red)
        #expect(doc.hitTest(CGPoint(x: 101, y: 200), tolerance: 3) == id)
        #expect(doc.hitTest(CGPoint(x: 200, y: 200), tolerance: 3) == nil)
    }
}

struct MeasurementTests {
    @Test func lineLengthIsInImagePixels() {
        let m = MeasureValue.line(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 30, y: 40), scale: 2)
        #expect(m == MeasureValue(length: 100, width: 60, height: 80))
    }

    @Test func rectSizeIsInImagePixels() {
        let m = MeasureValue.rect(CGRect(x: 5, y: 5, width: 100.5, height: 20.25), scale: 2)
        #expect(m == MeasureValue(length: nil, width: 201, height: 41))
    }
}

struct AnnotationToolTests {
    @Test func everyToolHasItsOwnLetter() {
        let letters = AnnotationTool.allCases.map(\.letter)
        #expect(Set(letters).count == AnnotationTool.allCases.count)
        #expect(AnnotationTool.forLetter("r") == .rectangle)
        #expect(AnnotationTool.forLetter("d") == .measure)
        #expect(AnnotationTool.forLetter("q") == nil)
    }
}

struct AnnotationBatchTests {
    let style = AnnotationTool.mosaic.defaultStyle

    @Test func addingManyAtOnceIsOneUndoStep() {
        var doc = AnnotationDocument(canvasSize: CGSize(width: 400, height: 300))
        let ids = doc.add(contentsOf: [.mosaic(CGRect(x: 0, y: 0, width: 10, height: 10)),
                                       .mosaic(CGRect(x: 20, y: 0, width: 10, height: 10))], style: style)
        #expect(ids.count == 2)
        #expect(doc.items.count == 2)
        doc.undo()
        #expect(doc.items.isEmpty)
    }

    @Test func addingNothingChangesNothing() {
        var doc = AnnotationDocument(canvasSize: CGSize(width: 400, height: 300))
        #expect(doc.add(contentsOf: [], style: style).isEmpty)
        #expect(!doc.canUndo)
    }
}

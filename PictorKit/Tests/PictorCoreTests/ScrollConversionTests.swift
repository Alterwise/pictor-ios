import CoreGraphics
import PictorCore
import Testing

struct ScrollConversionTests {
    let red = AnnotationStyle(color: .red, lineWidth: 4, fontSize: 20)

    @Test func areaAndWindowSelectionsCanTurnIntoScrollingCapture() {
        #expect(ScrollConversion.state(source: .area, hasEdits: false) == .enabled)
        #expect(ScrollConversion.state(source: .window, hasEdits: false) == .enabled)
    }

    @Test func editsDisableTheButton() {
        // 长截图会重新采集屏幕：已经画的标注、裁剪都会丢，先禁用。
        #expect(ScrollConversion.state(source: .area, hasEdits: true) == .disabled)
        #expect(ScrollConversion.state(source: .window, hasEdits: true) == .disabled)
    }

    @Test func reeditedImagesHaveNoScreenToScroll() {
        #expect(ScrollConversion.state(source: .reedit, hasEdits: false) == .hidden)
        #expect(ScrollConversion.state(source: .reedit, hasEdits: true) == .hidden)
    }

    @Test func documentKnowsWhenItHasEdits() {
        var doc = AnnotationDocument(canvasSize: CGSize(width: 400, height: 300))
        #expect(!doc.hasEdits)
        let id = doc.add(.rectangle(CGRect(x: 10, y: 10, width: 100, height: 50)), style: red)
        #expect(doc.hasEdits)
        doc.undo()
        #expect(!doc.hasEdits)
        doc.redo()
        doc.remove(id)
        // 画了又删掉：图上什么都没有，转长截图不丢东西。
        #expect(!doc.hasEdits)
        // 从左上角裁小：原点没变，大小变了，也算改过。
        doc.crop(to: CGRect(x: 0, y: 0, width: 200, height: 150))
        #expect(doc.hasEdits)
        doc.undo()
        #expect(!doc.hasEdits)
    }

    @Test func tipShowsTheShortcutAndWhatTheButtonDoes() {
        let combo = ShortcutMap.defaults[.scrollCapture]
        let shortcut = combo.map(KeyComboFormatter.string(for:))
        #expect(shortcut == "⌃⇧L")
        #expect(ScrollConversion.tip(title: "长截图", shortcut: shortcut, line: "用这块选区往下滚动拼接") == "长截图  ⌃⇧L\n用这块选区往下滚动拼接")
        // 没设快捷键时不写。
        #expect(ScrollConversion.tip(title: "Scrolling Capture", shortcut: nil, line: "Scroll this area") == "Scrolling Capture\nScroll this area")
    }
}

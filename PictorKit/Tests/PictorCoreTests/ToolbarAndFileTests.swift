import CoreGraphics
import Foundation
import Testing
@testable import PictorCore

/// 工具条摆放位置、文件名。
struct ToolbarPlacementTests {
    let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let toolbar = CGSize(width: 400, height: 40)

    @Test func goesBelowTheSelectionRightAligned() {
        let frame = ToolbarPlacement.frame(size: toolbar, selection: CGRect(x: 500, y: 300, width: 600, height: 300),
                                           within: bounds, gap: 8)
        #expect(frame == CGRect(x: 700, y: 608, width: 400, height: 40))
    }

    @Test func goesAboveWhenThereIsNoRoomBelow() {
        let frame = ToolbarPlacement.frame(size: toolbar, selection: CGRect(x: 500, y: 700, width: 600, height: 360),
                                           within: bounds, gap: 8)
        #expect(frame == CGRect(x: 700, y: 652, width: 400, height: 40))
    }

    @Test func goesInsideTheSelectionWhenItFillsTheScreen() {
        let frame = ToolbarPlacement.frame(size: toolbar, selection: bounds, within: bounds, gap: 8)
        #expect(frame == CGRect(x: 1512, y: 1032, width: 400, height: 40))
    }

    @Test func staysOnScreenWhenTheSelectionIsNarrowAndAtTheLeftEdge() {
        let frame = ToolbarPlacement.frame(size: toolbar, selection: CGRect(x: 0, y: 100, width: 100, height: 100),
                                           within: bounds, gap: 8)
        #expect(frame == CGRect(x: 0, y: 208, width: 400, height: 40))
    }
}

struct FileNamerTests {
    let zone = TimeZone(identifier: "Asia/Shanghai")!

    /// 2026-12-13 19:30:12（北京时间）。
    var date: Date {
        var components = DateComponents(year: 2026, month: 12, day: 13, hour: 19, minute: 30, second: 12)
        components.timeZone = zone
        return Calendar(identifier: .gregorian).date(from: components)!
    }

    @Test func nameHasTheAppNameAndTheLocalTime() {
        #expect(FileNamer.name(for: date, extension: "png", timeZone: zone, existing: []) == "Pictor 2026-12-13 19.30.12.png")
    }

    @Test func sameSecondGetsANumber() {
        let existing: Set<String> = ["Pictor 2026-12-13 19.30.12.png", "Pictor 2026-12-13 19.30.12 (2).png"]
        #expect(FileNamer.name(for: date, extension: "png", timeZone: zone, existing: existing)
                == "Pictor 2026-12-13 19.30.12 (3).png")
    }

    @Test func otherExtensionsDoNotCollide() {
        let existing: Set<String> = ["Pictor 2026-12-13 19.30.12.png"]
        #expect(FileNamer.name(for: date, extension: "jpg", timeZone: zone, existing: existing)
                == "Pictor 2026-12-13 19.30.12.jpg")
    }
}

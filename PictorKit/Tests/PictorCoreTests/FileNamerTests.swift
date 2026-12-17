import Foundation
import Testing
@testable import PictorCore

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

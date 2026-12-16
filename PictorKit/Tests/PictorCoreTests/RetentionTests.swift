import Foundation
import Testing
@testable import PictorCore

/// 保留期清理：早于 N 天的文件进清单，正好 N 天的不算。
struct RetentionTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    @Test func onlyFilesOlderThanTheCutoffAreListed() {
        let files = [
            StoredFile(path: "a.png", modified: now.addingTimeInterval(-31 * day)),
            StoredFile(path: "b.png", modified: now.addingTimeInterval(-30 * day)),
            StoredFile(path: "c.png", modified: now.addingTimeInterval(-29 * day)),
            StoredFile(path: "d.png", modified: now),
        ]
        #expect(Retention.expired(files, keepingDays: 30, now: now).map(\.path) == ["a.png"])
    }

    @Test func zeroOrNegativeDaysListNothing() {
        let files = [StoredFile(path: "a.png", modified: now.addingTimeInterval(-400 * day))]
        #expect(Retention.expired(files, keepingDays: 0, now: now).isEmpty)
    }
}

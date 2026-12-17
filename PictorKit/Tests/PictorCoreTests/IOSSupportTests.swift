import CoreGraphics
import Foundation
import PictorCore
import Testing

/// iOS 版用到的纯逻辑：分享收件箱、历史库、滑块改样式只算一步撤销。
struct IOSSupportTests {
    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("pictor-tests-" + UUID().uuidString, isDirectory: true)
    }

    // MARK: - 收件箱

    @Test func inboxKeepsOrderAndClears() throws {
        let inbox = SharedInbox(folder: temporaryFolder())
        defer { try? FileManager.default.removeItem(at: inbox.folder) }
        #expect(inbox.latest().isEmpty)
        try inbox.put([(Data("one".utf8), "PNG"), (Data("two".utf8), "jpg")])
        let files = inbox.latest()
        #expect(files.map(\.lastPathComponent) == ["000.png", "001.jpg"])
        #expect(try String(contentsOf: files[1], encoding: .utf8) == "two")
        inbox.clear(files)
        #expect(inbox.latest().isEmpty)
    }

    @Test func inboxReturnsNewestBatchAndDropsOlderOnes() throws {
        let inbox = SharedInbox(folder: temporaryFolder())
        defer { try? FileManager.default.removeItem(at: inbox.folder) }
        try inbox.put([(Data("old".utf8), "png")], now: Date(timeIntervalSince1970: 1000))
        try inbox.put([(Data("new".utf8), "png")], now: Date(timeIntervalSince1970: 2000))
        let files = inbox.latest()
        #expect(files.count == 1)
        #expect(try String(contentsOf: files[0], encoding: .utf8) == "new")
        inbox.clear(files)
        #expect(inbox.latest().isEmpty)
    }

    @Test func inboxClearOnlyTouchesItsOwnBatches() throws {
        let inbox = SharedInbox(folder: temporaryFolder())
        let outside = temporaryFolder()
        defer {
            try? FileManager.default.removeItem(at: inbox.folder)
            try? FileManager.default.removeItem(at: outside)
        }
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let file = outside.appendingPathComponent("keep.png")
        try Data("x".utf8).write(to: file)
        inbox.clear([file])
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func inboxCleansExtensions() throws {
        let inbox = SharedInbox(folder: temporaryFolder())
        defer { try? FileManager.default.removeItem(at: inbox.folder) }
        try inbox.put([(Data(), "../p/ng"), (Data(), "")])
        #expect(inbox.latest().map(\.lastPathComponent) == ["000.png", "001.dat"])
    }

    // MARK: - 历史库

    @Test func historyAddsListsAndRemoves() throws {
        let history = HistoryFolder(root: temporaryFolder())
        defer { try? FileManager.default.removeItem(at: history.root) }
        let utc = TimeZone(identifier: "UTC")!
        let first = try history.add(Data("a".utf8), thumb: Data("t".utf8), ext: "png",
                                    now: Date(timeIntervalSince1970: 0), timeZone: utc)
        let second = try history.add(Data("b".utf8), thumb: nil, ext: "jpg",
                                     now: Date(timeIntervalSince1970: 60), timeZone: utc)
        #expect(first == "Pictor 1970-01-01 00.00.00.png")
        #expect(history.files().map(\.path) == [second, first])
        #expect(FileManager.default.fileExists(atPath: history.thumbURL(first)!.path))
        history.remove([first])
        #expect(history.files().map(\.path) == [second])
        #expect(!FileManager.default.fileExists(atPath: history.thumbURL(first)!.path))
    }

    @Test func historyReplacesTheSameEdit() throws {
        let history = HistoryFolder(root: temporaryFolder())
        defer { try? FileManager.default.removeItem(at: history.root) }
        let now = Date(timeIntervalSince1970: 100)
        let first = try history.add(Data("a".utf8), thumb: nil, ext: "png", now: now)
        let again = try history.add(Data("b".utf8), thumb: nil, ext: "png", now: now, replacing: first)
        #expect(history.files().map(\.path) == [again])
        #expect(try Data(contentsOf: history.imageURL(again)!) == Data("b".utf8))
    }

    @Test func historyRejectsUnsafeNames() {
        let history = HistoryFolder(root: temporaryFolder())
        for name in ["../x.png", "a/b.png", ".hidden.png", "", "x.txt", "x\0.png"] {
            #expect(history.imageURL(name) == nil)
            #expect(history.thumbURL(name) == nil)
        }
        #expect(history.imageURL("Pictor 2026-12-17 10.00.00 (2).png") != nil)
    }

    @Test func historyCleansOldImages() throws {
        let history = HistoryFolder(root: temporaryFolder())
        defer { try? FileManager.default.removeItem(at: history.root) }
        let now = Date(timeIntervalSince1970: 100 * 86_400)
        let old = try history.add(Data("a".utf8), thumb: nil, ext: "png", now: now.addingTimeInterval(-31 * 86_400))
        let recent = try history.add(Data("b".utf8), thumb: nil, ext: "png", now: now.addingTimeInterval(-29 * 86_400))
        #expect(history.clean(keepingDays: 0, now: now).isEmpty)
        #expect(history.clean(keepingDays: 30, now: now) == [old])
        #expect(history.files().map(\.path) == [recent])
    }

    // MARK: - 链接

    @Test func linksRoundTripAndRejectBadNames() {
        let name = "Pictor 2026-12-17 10.00.00 (2).png"
        for link in [PictorLink.latestScreenshot, .inbox, .library, .history(name)] {
            #expect(PictorLink(link.url) == link)
        }
        for bad in ["pictor://history?name=../../x.png", "pictor://history?name=a/b.png", "pictor://nope", "https://latest"] {
            #expect(PictorLink(URL(string: bad)!) == nil)
        }
    }

    // MARK: - 连续改样式

    @Test func draggingASliderIsOneUndoStep() {
        var document = AnnotationDocument(canvasSize: CGSize(width: 100, height: 100))
        let id = document.add(.rectangle(CGRect(x: 0, y: 0, width: 10, height: 10)),
                              style: AnnotationStyle(color: .red, lineWidth: 3, fontSize: 16))
        for width in [4.0, 5, 6] {
            document.setStyle(id, style: AnnotationStyle(color: .red, lineWidth: width, fontSize: 16), merging: true)
        }
        document.endStyleRun()
        document.setStyle(id, style: AnnotationStyle(color: .red, lineWidth: 9, fontSize: 16), merging: true)
        #expect(document.item(id)?.style.lineWidth == 9)
        document.undo()
        #expect(document.item(id)?.style.lineWidth == 6)
        document.undo()
        #expect(document.item(id)?.style.lineWidth == 3)
        document.undo()
        #expect(document.items.isEmpty)
        let before = document.changeCount
        document.redo()
        #expect(document.changeCount == before + 1)
    }
}

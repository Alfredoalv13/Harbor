import XCTest
@testable import HarborMarketing

final class SnapshotTests: XCTestCase {
    func data() -> MarketingData {
        var d = MarketingData()
        for n in 1...279 {
            var i = Idea(id: String(format: "SP-%03d", n), app: "Sprout", hook: "Hook \(n)", brief: String(repeating: "A long story brief sentence. ", count: 120), proof: "proof", status: n % 5 == 0 ? .ready : .idea)
            i.versions = [IdeaVersion(kind: .video, state: .made, file: "/Users/me/Desktop/secret/clip.mov")]
            i.takes = [Take(n: 1, file: "/Users/me/Desktop/HarborContent/raw/\(i.id)_x_take1.mov", at: Date())]
            d.ideas.append(i)
        }
        for n in 0..<400 { d.log.append(PostLogEntry(date: Date().addingTimeInterval(Double(-n) * 3600), channel: .instagram, accountID: "instagram-sprout", ideaID: "SP-001", link: "https://x/\(n)", caption: String(repeating: "c", count: 400), metrics: ["d7": Metrics(views: n)])) }
        return d
    }
    func testSnapshotStaysUnderTheRecordLimitAndKeepsNoFilePaths() throws {
        let s = MarketingSnapshot.build(data())
        let bytes = try s.data()
        XCTAssertLessThanOrEqual(bytes.count, MarketingSnapshot.maxBytes)
        XCTAssertEqual(s.ideas.count, 279, "every idea reaches the companion copy")
        let text = String(decoding: bytes, as: UTF8.self)
        XCTAssertFalse(text.contains("/Users/me"), "file paths stay on the Mac")
        XCTAssertTrue(text.contains("SP-001_x_take1.mov"))
        XCTAssertEqual(try MarketingSnapshot.decode(bytes)?.data(), bytes, "survives the round trip")
    }
    func testStableDataIgnoresBuildTime() throws {
        let d = data()
        let a = MarketingSnapshot.build(d, now: Date(timeIntervalSince1970: 1_000)), b = MarketingSnapshot.build(d, now: Date(timeIntervalSince1970: 9_000))
        XCTAssertEqual(try a.stableData(), try b.stableData())
        XCTAssertNotEqual(try a.data(), try b.data())
    }
    func testQueueAndFileNamesTravel() {
        let s = MarketingSnapshot.build(data())
        XCTAssertEqual(s.queue.first, "SP-005"); XCTAssertEqual(s.fileNames["SP-005"], "SP-005_hook-5_take2.mov")
    }
}

final class DemoContentTests: XCTestCase {
    func testDemoFillsEveryTabAndIsInternallyConsistent() throws {
        let d = DemoContent.make()
        XCTAssertGreaterThanOrEqual(d.ideas.count, 20)
        XCTAssertEqual(Set(d.ideas.map(\.category)).count, IdeaCategory.allCases.count, "every category appears")
        XCTAssertTrue(d.ideas.contains { $0.language == .es } && d.ideas.contains { $0.verify } && d.ideas.contains { $0.hold })
        XCTAssertEqual(Set(d.ideas.map(\.status)), Set(IdeaStatus.allCases), "every status appears")
        XCTAssertFalse(RecordingQueue.queue(d).isEmpty)
        XCTAssertGreaterThan(d.schedule.count, 15); XCTAssertTrue(d.schedule.contains { $0.repost == 5 })
        XCTAssertGreaterThan(d.log.count, 15)
        XCTAssertTrue(d.comments.contains { $0.status == .new } && d.comments.contains { !$0.draft.isEmpty })
        XCTAssertTrue(d.outreach.contains { d.outreachIsSkipped($0) }, "a competitor is flagged")
        XCTAssertEqual(d.funnel.count, 8); XCTAssertEqual(d.followers.count, 48)
        XCTAssertFalse(d.suggestions.isEmpty)
        XCTAssertFalse(ScoreboardBuilder.build(d, window: "d7").doubleDown.isEmpty, "the scoreboard has something to double down on")
        // Every post, comment and conversion points at something that exists.
        XCTAssertTrue(d.log.allSatisfy { d.account($0.accountID) != nil && d.idea($0.ideaID) != nil })
        XCTAssertTrue(d.conversions.allSatisfy { c in (c.logID == nil || d.log.contains { $0.id == c.logID }) && (c.outreachID == nil || d.outreach.contains { $0.id == c.outreachID }) })
        // X posts are kept apart the way the rule says.
        let x = d.schedule.filter { $0.channel == .x }
        XCTAssertTrue(x.allSatisfy { Spacing.conflicts(for: $0, among: x, rules: d.spacing, accounts: d.accounts).isEmpty })
        // Nothing on the calendar is blocked by the demo's own truth list.
        for s in d.schedule { XCTAssertFalse(TruthChecker.check(idea: d.idea(s.ideaID)!, version: nil, data: d).contains { $0.severity == .block }, s.ideaID) }
        XCTAssertLessThanOrEqual(try MarketingSnapshot.build(d).data().count, MarketingSnapshot.maxBytes)
    }
}

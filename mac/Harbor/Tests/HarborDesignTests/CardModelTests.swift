import XCTest
@testable import HarborDesign

final class CardModelTests: XCTestCase {
    func p(_ id: String = "a", claude: Int = 0, ci: String = "unknown", prs: Int? = nil, tasks: Int = 0, dirty: Bool = false, stale: Int = 0, stage: String = "building", last: String = "", mrr: Double? = nil, visitors: Double? = nil, convos: [Int] = []) -> HarborProjectInput {
        HarborProjectInput(id: id, name: "App \(id)", stage: stage, claude: claude, tasks: tasks, prs: prs, ci: ci, dirty: dirty, staleDays: stale, commits30d: 10, sessions30d: 5, merged30d: 2, weeklyConvos: convos, last: last, mrr: mrr, visitorsPerDay: visitors)
    }

    func testStateOrder() {
        XCTAssertEqual(HarborCard.state(p(claude: 2)), .needsYou("2 asks"))
        XCTAssertEqual(HarborCard.state(p(ci: "fail")), .needsYou("CI failing"))
        XCTAssertEqual(HarborCard.state(p(stale: 74)), .quiet(days: 74))
        XCTAssertEqual(HarborCard.state(p(prs: 3)), .toReview)
        XCTAssertEqual(HarborCard.state(p()), .allClear)
        XCTAssertTrue(HarborCard.state(p(claude: 1, stale: 100)).isLifted)   // a waiting agent beats being quiet
    }

    func testNeedsScoreRanksAsksAboveTasks() {
        XCTAssertGreaterThan(HarborCard.needsScore(p(claude: 1)), HarborCard.needsScore(p(tasks: 2)))
        XCTAssertGreaterThan(HarborCard.needsScore(p(ci: "fail")), HarborCard.needsScore(p(prs: 1)))
    }

    func testManyTasksDoNotOutrankAWaitingAgent() {
        XCTAssertGreaterThan(HarborCard.needsScore(p(claude: 4)), HarborCard.needsScore(p(claude: 2, tasks: 17)))
    }

    func testChipsCapAtThree() {
        let m = HarborCard.make(p(claude: 4, ci: "fail", prs: 2, tasks: 3, dirty: true))
        XCTAssertEqual(m.chips.count, 3); XCTAssertEqual(m.overflowChips, 2)
        XCTAssertEqual(m.chips.first?.kind, .ask)
    }

    func testShippedParsing() {
        let f = HarborCard.shipped(from: "feat: add honeypot spam protection to contact form · 7d ago")!
        XCTAssertEqual(f.kind, .feature); XCTAssertEqual(f.text, "Add honeypot spam protection to contact form"); XCTAssertEqual(f.age, "7d"); XCTAssertEqual(f.ageDays, 7)
        let x = HarborCard.shipped(from: "fix(ui): correct colors (#31) · 65d ago")!
        XCTAssertEqual(x.kind, .fix); XCTAssertEqual(x.text, "Correct colors")
        let c = HarborCard.shipped(from: "chore(website): point downloads at 0.3.10 (#88) · 0d ago")!
        XCTAssertEqual(c.kind, .update); XCTAssertEqual(c.age, "today")
        XCTAssertEqual(HarborCard.shipped(from: "Initial commit: sources · 0d ago")?.kind, .release)
        XCTAssertNil(HarborCard.shipped(from: ""))
        XCTAssertNil(HarborCard.shipped(from: "No commits found"))
    }

    func testKPISlots() {
        XCTAssertEqual(HarborCard.kpis(p(convos: Array(repeating: 1, count: 12))).map(\.label), ["Chats 12w", "Commits 30d", "Merged 30d"])
        XCTAssertEqual(HarborCard.kpis(p(mrr: 1240, visitors: 140)).map(\.label), ["MRR", "Visitors/day", "Chats 12w"])
        XCTAssertEqual(HarborCard.kpis(p(mrr: 1240))[0].value, "$1,240")
        let shipped = HarborCard.kpis(p(stage: "shipped"))
        XCTAssertTrue(shipped[0].isConnectPrompt); XCTAssertEqual(shipped.count, 3)
        XCTAssertFalse(HarborCard.kpis(p(stage: "building"))[0].isConnectPrompt)
    }

    func testChatTrend() {
        let up = HarborCard.kpis(p(convos: [0, 0, 0, 0, 0, 0, 5, 5, 5, 5, 5, 5]))[0]
        XCTAssertEqual(up.trend, .up("new"))
        let x3 = HarborCard.kpis(p(convos: [1, 1, 1, 1, 1, 1, 4, 4, 4, 4, 4, 4]))[0]
        XCTAssertEqual(x3.trend, .up("4.0×"))
        let down = HarborCard.kpis(p(convos: [4, 4, 4, 4, 4, 4, 2, 2, 2, 2, 2, 2]))[0]
        XCTAssertEqual(down.trend, .down("50%"))
    }

    func testHealthMatchesWebRule() {
        // CI ok (w2, 1.0), 0 asks (1.5, 1.0), 0 PRs (1, 1.0), momentum (10 + 10)/70 = .286 -> .2 + .343 = .543 (w2), clean (.7, 1.0), recency 0 d -> 1.0 (1.8)
        let h = HarborCard.health(p(ci: "ok", prs: 0))
        let momentum: Double = 0.2 + (20.0 / 70.0) * 1.2
        let weighted: Double = 2.0 + 1.5 + 1.0 + 2.0 * momentum + 0.7 + 1.8
        XCTAssertEqual(h, Int((weighted / 9.0 * 100.0).rounded()))
        XCTAssertNil(HarborCard.health(HarborProjectInput(id: "x", name: "x", claude: 0, ci: "unknown", dirty: false, hasRepo: false, staleDays: 999)))
    }

    func testColorIsStableAndGlyphContrastPasses() {
        XCTAssertEqual(AppColor.index(for: "sprout"), AppColor.index(for: "sprout"))
        for hex in HarborColor.appHex {
            let ink = AppColor.glyphIsDark(on: hex) ? UInt32(0x241812) : 0xFFFFFF
            XCTAssertGreaterThanOrEqual(AppColor.contrast(hex, ink), 3.0, "glyph on \(String(hex, radix: 16))")
        }
        XCTAssertGreaterThanOrEqual(AppColor.contrast(0xF97316, 0x1A0F0A), 4.5)   // button label on orange
    }

    func testSymbols() {
        XCTAssertEqual(HarborCard.symbol(forName: "Focus Timer", kind: "mac"), "timer")
        XCTAssertEqual(HarborCard.symbol(forName: "Unknown thing", kind: "web"), "globe")
    }
}

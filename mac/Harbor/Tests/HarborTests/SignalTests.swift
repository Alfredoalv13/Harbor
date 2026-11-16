import XCTest
@testable import Harbor

final class SignalTests: XCTestCase {
    private func project(_ id: String, claude: Int = 0, ci: String = "ok", prs: Int? = 0, questions: [String] = []) -> Project {
        let qs = questions.map { #"{"text":"\#($0)","sessionId":"s-\#($0)","desktopId":null,"cwd":"/x","title":"t","ts":"2026-10-16T10:00:00Z","file":"f","branch":null}"# }.joined(separator: ",")
        let prsJSON = prs.map(String.init) ?? "null"
        let json = """
        {"id":"\(id)","name":"Project \(id)","stage":"building","kind":"mac","claude":\(claude),"tasks":0,"prs":\(prsJSON),"ci":"\(ci)","dirty":false,"staleDays":0,
         "commits":1,"commits30d":1,"sessions30d":1,"merged30d":0,"mrr":null,"visitors":null,"gist":"","last":"","now":"","next":"","prev":"","questions":[\(qs)],"conversations":[]}
        """
        return try! JSONDecoder().decode(Project.self, from: Data(json.utf8))
    }

    func testNewQuestionAndCIFailure() {
        let old = [project("a"), project("b")]
        let new = [project("a", claude: 1, questions: ["Which paywall?"]), project("b", ci: "fail")]
        let s = SignalDiff.signals(old: old, new: new)
        XCTAssertEqual(s.map(\.kind), [.claude, .ci])
        XCTAssertEqual(s[0].body, "Which paywall?")
    }

    func testUnchangedAndNewProjectsAreSilent() {
        let old = [project("a", claude: 1, ci: "fail", questions: ["q"])]
        let new = [project("a", claude: 1, ci: "fail", questions: ["q"]), project("c", claude: 2, ci: "fail", questions: ["x", "y"])]
        XCTAssertTrue(SignalDiff.signals(old: old, new: new).isEmpty)
    }

    func testPullRequestIncrease() {
        let s = SignalDiff.signals(old: [project("a", prs: 1)], new: [project("a", prs: 3)])
        XCTAssertEqual(s.first?.body, "3 open pull requests.")
        XCTAssertTrue(SignalDiff.signals(old: [project("a", prs: nil)], new: [project("a", prs: 2)]).isEmpty)
    }

    func testQuietHoursCrossMidnight() {
        XCTAssertTrue(QuietHours.contains(hour: 23, start: 22, end: 7))
        XCTAssertTrue(QuietHours.contains(hour: 3, start: 22, end: 7))
        XCTAssertFalse(QuietHours.contains(hour: 12, start: 22, end: 7))
        XCTAssertTrue(QuietHours.contains(hour: 9, start: 9, end: 17))
        XCTAssertFalse(QuietHours.contains(hour: 17, start: 9, end: 17))
        XCTAssertFalse(QuietHours.contains(hour: 5, start: 5, end: 5))
    }

    func testSummaryLine() {
        XCTAssertEqual(project("a", claude: 2, ci: "fail", prs: 1).summaryLine, "2 questions · CI failing · 1 PR")
    }
}

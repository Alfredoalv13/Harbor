import XCTest
import HarborSync
@testable import HarborMobile

final class SceneDataTests: XCTestCase {
    func testScanFormatHasWhatTheSceneReads() throws {
        let s = SampleData.make().projects
        let data = SceneData.json(s).data(using: .utf8)!
        let list = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(list.count, s.count)
        let v = try XCTUnwrap(list.first { $0["id"] as? String == "lumen" })
        for key in ["id", "name", "stage", "kind", "claude", "tasks", "dirty", "staleDays", "commits30d", "sessions30d", "weeklyCommits", "weeklyConvos", "questions", "conversations", "ci"] { XCTAssertNotNil(v[key], key) }
        XCTAssertEqual(v["claude"] as? Int, 1)
        XCTAssertEqual((v["weeklyCommits"] as? [Int])?.count, 12)
        XCTAssertTrue(v["prs"] is NSNull || v["prs"] is Int)
    }
    func testNamesCannotCloseTheScriptTag() {
        var p = SampleData.make().projects[0]; p.name = "</script><b>x"
        XCTAssertFalse(SceneData.json([p]).contains("</script"))
    }
    func testEmptyPortfolioIsAnEmptyList() { XCTAssertEqual(SceneData.json([]), "[]") }
}

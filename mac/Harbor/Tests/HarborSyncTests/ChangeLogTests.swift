import XCTest
@testable import HarborSync

final class ChangeLogTests: XCTestCase {
    private func tmp() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("cl-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    private func write(_ json: String, _ name: String, in root: URL, dir: String = "worklog") {
        let d = root.appendingPathComponent(dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try? Data(json.utf8).write(to: d.appendingPathComponent(name))
    }

    func testAliasesMatchShortNameIdAndFullName() {
        let n = "Sprout - Voice to Text", id = "sprout"
        XCTAssertTrue(ChangeLog.matches("Sprout", name: n, id: id))
        XCTAssertTrue(ChangeLog.matches("sprout", name: n, id: id))
        XCTAssertTrue(ChangeLog.matches("Sprout - Voice to Text", name: n, id: id))
        XCTAssertTrue(ChangeLog.matches("Tempo", name: "Tempo - Task Timer & Productivity", id: "tempo"))
        XCTAssertTrue(ChangeLog.matches("tempo", name: "Tempo - Task Timer & Productivity", id: "tempo"))
        XCTAssertFalse(ChangeLog.matches("Sprout Clips", name: n, id: id))
        XCTAssertFalse(ChangeLog.matches("Studio", name: "Acme Studio", id: "studio"), "cross-app work belongs to no single app")
        XCTAssertFalse(ChangeLog.matches("", name: n, id: id))
    }

    func testLoadSortsNewestFirstAndSkipsBadFiles() {
        let r = tmp()
        write(#"{"id":"a","when":"2026-10-01T10:00:00Z","actor":"Claude","app":"X","event":"old"}"#, "a.json", in: r)
        write(#"{"id":"b","when":"2026-10-03T10:00:00.250Z","actor":"Claude","app":"X","type":"fix","version":"1.2.0","event":"new"}"#, "b.json", in: r)
        write("not json", "c.json", in: r)
        write(#"{"id":"d","when":"2026-10-02T10:00:00Z","actor":"Claude","app":"X"}"#, "d.json", in: r)   // no event text
        write(#"{"id":"e","when":"2026-10-02T10:00:00Z","actor":"Claude","app":"X","event":"hidden"}"#, ".e.json", in: r)
        XCTAssertEqual(ChangeLog.load(root: r).map(\.id), ["b", "a"])
        XCTAssertEqual(ChangeLog.load(root: r)[0].version, "1.2.0")
        XCTAssertEqual(ChangeLog.load(root: tmp()), [])
    }

    func testWriteRoundTripsAndNeverOverwrites() throws {
        let r = tmp()
        let e = ChangeEvent(id: ChangeLog.newID(actor: "Me"), when: "2026-10-27T10:00:00Z", actor: "Me", app: "X", type: "fix", version: "1.0", status: "Done", event: "Fixed it", details: nil, link: nil)
        try ChangeLog.write(e, root: r)
        XCTAssertEqual(ChangeLog.load(root: r), [e])
        XCTAssertThrowsError(try ChangeLog.write(e, root: r), "an existing entry is never replaced")
        for bad in ["", "../x", ".hidden", "a/b"] {
            var b = e; b.id = bad
            XCTAssertThrowsError(try ChangeLog.write(b, root: r), "id \(bad)")
        }
        var empty = e; empty.id = "ok-id"; empty.event = ""
        XCTAssertThrowsError(try ChangeLog.write(empty, root: r))
        XCTAssertEqual(ChangeLog.folderName("Sprout - Voice to Text"), "sprout")
        XCTAssertEqual(ChangeLog.folderName("Tempo - Task Timer"), "tempo")
    }

    func testAppDocsBuilderMatchesAppsAndCapsSize() throws {
        let r = tmp()
        write(#"{"id":"a","when":"2026-10-01T10:00:00Z","actor":"Claude","app":"Sprout","event":"one"}"#, "a.json", in: r)
        write(#"{"id":"b","when":"2026-10-02T10:00:00Z","actor":"Claude","app":"Chatter","event":"other app"}"#, "b.json", in: r)
        write("# Product", "product.md", in: r, dir: "apps/sprout")
        write(String(repeating: "x", count: AppDocsBuilder.maxPitchBytes + 10), "pitch.html", in: r, dir: "apps/sprout")
        let out = AppDocsBuilder.build(projects: [("sprout", "Sprout - Voice to Text"), ("note-taker", "Chatter - Meeting Note Taker"), ("empty", "Empty")], root: r)
        XCTAssertEqual(Set(out.map(\.projectId)), ["sprout", "note-taker"], "an app with nothing to show gets no record")
        let v = try XCTUnwrap(out.first { $0.projectId == "sprout" })
        XCTAssertEqual(v.changes.map(\.id), ["a"]); XCTAssertEqual(v.product, "# Product")
        XCTAssertNil(v.pitch); XCTAssertEqual(v.pitchTooLarge, true)
        XCTAssertEqual(out.first { $0.projectId == "note-taker" }?.changes.map(\.id), ["b"])
    }

    func testKindFallsBackFromCategory() {
        func e(_ t: String?, _ c: String?) -> ChangeKind { ChangeKind.resolve(type: t, category: c) }
        XCTAssertEqual(e("fix", nil), .fix)
        XCTAssertEqual(e("UI", nil), .design)
        XCTAssertEqual(e("bug", "Coding"), .fix)
        XCTAssertEqual(e(nil, "Release"), .release)
        XCTAssertEqual(e("???", nil), .other)
    }

    func testDocsFolderMatchesAliasesAndRejectsSymlinkedFiles() throws {
        let r = tmp()
        write("# Product", "product.md", in: r, dir: "apps/sprout")
        let f = try XCTUnwrap(AppDocs.folder(root: r, name: "Sprout - Voice to Text", id: "sprout"))
        XCTAssertNotNil(AppDocs.file(AppDocs.productFile, in: f))
        XCTAssertNil(AppDocs.file(AppDocs.pitchFile, in: f))
        try FileManager.default.createSymbolicLink(at: f.appendingPathComponent("pitch.html"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        XCTAssertNil(AppDocs.file(AppDocs.pitchFile, in: f))
        XCTAssertNil(AppDocs.folder(root: r, name: "Chatter", id: "note-taker"))
    }
}

final class MiniMarkdownTests: XCTestCase {
    func testBlocks() {
        let h = MiniMarkdown.html("---\ntype: x\n---\n# Title\n\nHello **bold** and *it* and `a<b`.\n\n- one\n  - nested\n- two\n\n1. first\n\n> quote\n\n| A | B |\n|---|---|\n| 1 | 2 |\n\n```\n<b>raw</b>\n```")
        XCTAssertTrue(h.contains("<h1>Title</h1>")); XCTAssertFalse(h.contains("type: x"))
        XCTAssertTrue(h.contains("<strong>bold</strong>")); XCTAssertTrue(h.contains("<em>it</em>")); XCTAssertTrue(h.contains("<code>a&lt;b</code>"))
        XCTAssertTrue(h.contains("<ul><li>one<ul><li>nested</li></ul></li>\n") || h.contains("<ul><li>one<ul><li>nested</li></ul>"))
        XCTAssertTrue(h.contains("<ol><li>first</li></ol>")); XCTAssertTrue(h.contains("<blockquote>quote</blockquote>"))
        XCTAssertTrue(h.contains("<th>A</th>")); XCTAssertTrue(h.contains("<td>2</td>")); XCTAssertTrue(h.contains("&lt;b&gt;raw&lt;/b&gt;"))
    }
    func testMarkupAndUnsafeLinksAreNeutralised() {
        let h = MiniMarkdown.html("<script>alert(1)</script> [x](javascript:alert(1)) [ok](https://example.com) [[Note|alias]]")
        XCTAssertFalse(h.contains("<script>")); XCTAssertFalse(h.contains("href=\"javascript"))
        XCTAssertTrue(h.contains("<a href=\"https://example.com\">ok</a>")); XCTAssertTrue(h.contains("alias"))
    }
}

final class DocSandboxTests: XCTestCase {
    func u(_ s: String) -> URL? { URL(string: s) }
    func testOnlyTheDocumentItselfIsAllowed() {
        XCTAssertEqual(DocSandbox.decide(url: u("about:blank"), userTappedLink: false), .allow)
        XCTAssertEqual(DocSandbox.decide(url: u("about:blank#faq"), userTappedLink: true), .allow)
        XCTAssertEqual(DocSandbox.decide(url: u("https://evil.example/x"), userTappedLink: false), .cancel, "a script navigating away is cancelled")
        XCTAssertEqual(DocSandbox.decide(url: u("https://example.com"), userTappedLink: true), .openExternally)
        XCTAssertEqual(DocSandbox.decide(url: u("mailto:a@b.co"), userTappedLink: true), .openExternally)
        for bad in ["file:///etc/hosts", "javascript:alert(1)", "data:text/html,hi", "about:srcdoc", "tel:123", "hb://app/x"] {
            XCTAssertEqual(DocSandbox.decide(url: u(bad), userTappedLink: true), .cancel, bad)
        }
        XCTAssertEqual(DocSandbox.decide(url: nil, userTappedLink: true), .cancel)
    }
    func testPolicyIsAlwaysTheFirstThingInTheDocument() {
        let tricky = ["<!-- <head> --><header>x</header><script>var s='<head>'</script>", "<!doctype html><html><head></head><body></body></html>", "", "<HEAD>", "<p>bare</p>"]
        for h in tricky {
            let out = DocSandbox.harden(h)
            XCTAssertTrue(out.hasPrefix("<!doctype html><meta http-equiv=\"Content-Security-Policy\""), h)
            XCTAssertTrue(out.hasSuffix(h)); XCTAssertEqual(out.components(separatedBy: "Content-Security-Policy").count, 2, "exactly one policy")
        }
        XCTAssertTrue(DocSandbox.csp.contains("default-src 'none'") && DocSandbox.csp.contains("form-action 'none'"))
    }
}

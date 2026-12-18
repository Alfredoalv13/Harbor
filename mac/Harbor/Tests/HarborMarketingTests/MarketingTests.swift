import XCTest
@testable import HarborMarketing

final class MarketingTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.firstWeekday = 2; return c }
    func d(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func idea(_ id: String = "SP-001", hook: String = "Dictate in airplane mode", verify: Bool = false, hold: Bool = false, status: IdeaStatus = .ready) -> Idea {
        Idea(id: id, app: "Sprout", category: .tip, hook: hook, brief: "Turn Wi-Fi off and dictate.", proof: "Airplane mode icon on screen", status: status, verify: verify, hold: hold)
    }

    // MARK: Import
    func testImportAliasesFlagsAndReimport() {
        let json = """
        {"ideas":[{"idea_id":"sp-001","product":"Sprout","type":"How-to","lang":"Spanish","title":"Dicta sin internet","story_brief":"Apaga el Wi-Fi","proof_on_screen":"Modo avión","flags":["VERIFY"]},
                  {"id":"SP-002","category":"Myths","language":"en","hook":"Dictation is slow","HOLD":true},
                  {"hook":"no id"}]}
        """.data(using: .utf8)!
        var data = MarketingData()
        let r = IdeaImporter.importIdeas(from: json, into: &data)
        XCTAssertEqual(r.added, 2); XCTAssertEqual(r.skipped, 1)
        let a = data.idea("SP-001")!
        XCTAssertEqual(a.category, .howto); XCTAssertEqual(a.language, .es); XCTAssertTrue(a.verify); XCTAssertFalse(a.hold); XCTAssertEqual(a.app, "Sprout")
        XCTAssertEqual(a.proof, "Modo avión")
        XCTAssertTrue(data.idea("SP-002")!.hold); XCTAssertEqual(data.idea("SP-002")!.category, .myth)
        data.setStatus("SP-001", .ready)
        let again = IdeaImporter.importIdeas(from: json, into: &data)
        XCTAssertEqual(again.added, 0); XCTAssertEqual(again.existing, 2)
        XCTAssertEqual(data.idea("SP-001")!.status, .ready, "re-import must not reset local progress")
    }
    func testImportArrayAndKeyedShapes() {
        var data = MarketingData()
        XCTAssertEqual(IdeaImporter.importIdeas(from: Data(#"[{"id":"SP-010","hook":"a"}]"#.utf8), into: &data).added, 1)
        XCTAssertEqual(IdeaImporter.importIdeas(from: Data(#"{"SP-011":{"hook":"b"},"SP-012":{"hook":"c"}}"#.utf8), into: &data).added, 2)
        XCTAssertEqual(IdeaImporter.importIdeas(from: Data("nope".utf8), into: &data).added, 0)
    }

    // MARK: Recording
    func testFileNameAndSlug() {
        var i = idea(hook: "Dictate in Airplane Mode — no Wi-Fi needed, really!")
        XCTAssertEqual(RecordingQueue.fileName(i), "SP-001_dictate-in-airplane-mode-no-wi-fi_take1.mov")
        i.takes = [Take(n: 1, file: "x", at: Date())]
        XCTAssertTrue(RecordingQueue.fileName(i).hasSuffix("_take2.mov"))
        XCTAssertEqual(RecordingQueue.slug("¿Cómo dictar?"), "como-dictar")
        XCTAssertEqual(RecordingQueue.slug("!!!"), "untitled")
    }
    func testClipsFoundInRawFolder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for n in ["SP-001_a_take1.mov", "SP-001_a_take3.mp4", "SP-002_b_take1.mov", "notes.txt"] { FileManager.default.createFile(atPath: dir.appendingPathComponent(n).path, contents: Data()) }
        let c = RecordingQueue.clips(for: idea(), in: dir)
        XCTAssertEqual(c.map(\.take), [1, 3])
    }
    func testQueueOrderSkipsHoldAndUnready() {
        var data = MarketingData()
        data.ideas = [idea("SP-003"), idea("SP-001", hold: true), idea("SP-002"), idea("SP-004", status: .idea)]
        XCTAssertEqual(RecordingQueue.queue(data).map(\.id), ["SP-002", "SP-003"])
        data.moveInQueue("SP-003", by: -1)
        XCTAssertEqual(RecordingQueue.queue(data).map(\.id), ["SP-003", "SP-002"])
    }
    func testRecordTakeMovesForwardOnly() {
        var data = MarketingData(); data.ideas = [idea(), idea("SP-002", status: .posted)]
        data.recordTake(idea: "SP-001", take: Take(n: 1, file: "f", at: Date())); data.recordTake(idea: "SP-002", take: Take(n: 1, file: "f", at: Date()))
        XCTAssertEqual(data.idea("SP-001")!.status, .recorded); XCTAssertEqual(data.idea("SP-002")!.status, .posted)
    }

    // MARK: Repost plan and spacing
    func testRepostPlanHasSixStepsAndCyclesVariations() {
        var data = MarketingData(); data.ideas = [idea()]
        data.ideas[0].versions = [IdeaVersion(kind: .video, state: .made), IdeaVersion(kind: .mirrored)]
        let steps = RepostPlanner.plan(idea: data.ideas[0], first: d("2026-11-02T15:00:00Z"), channel: .instagram, accountID: "instagram-sprout", existing: [], data: data, calendar: cal)
        XCTAssertEqual(steps.map(\.label), ["R0", "R1", "R2", "R3", "R4", "R5"])
        XCTAssertEqual(steps.map(\.item.kind), [.video, .mirrored, .newHook, .text, .mirrored, .newHook])
        XCTAssertEqual(steps[1].item.date, d("2026-12-02T15:00:00Z")); XCTAssertEqual(steps[2].item.date, d("2027-02-02T15:00:00Z"))
        XCTAssertFalse(steps[1].versionMissing); XCTAssertTrue(steps[2].versionMissing)
        XCTAssertEqual(data.repost.gapMonths.allSatisfy { (1...2).contains($0) }, true)
    }
    func testXAccountsKeptFourHoursApart() {
        let data = MarketingData()
        let a = ScheduledItem(date: d("2026-11-02T15:00:00Z"), channel: .x, accountID: "x-acmestudio", ideaID: "SP-001", kind: .text)
        var b = ScheduledItem(date: d("2026-11-02T17:00:00Z"), channel: .x, accountID: "x-sprout", ideaID: "SP-002", kind: .text)
        XCTAssertEqual(Spacing.conflicts(for: b, among: [a], rules: data.spacing, accounts: data.accounts).count, 1)
        b.date = d("2026-11-02T19:00:00Z")
        XCTAssertTrue(Spacing.conflicts(for: b, among: [a], rules: data.spacing, accounts: data.accounts).isEmpty)
        b.date = d("2026-11-02T16:00:00Z")
        XCTAssertEqual(Spacing.nextFreeSlot(for: b, among: [a], rules: data.spacing, accounts: data.accounts), d("2026-11-02T19:00:00Z"))
        var same = b; same.accountID = "x-acmestudio"; same.date = a.date
        XCTAssertTrue(Spacing.conflicts(for: same, among: [a], rules: data.spacing, accounts: data.accounts).isEmpty, "the rule is between two X accounts")
        var ig = b; ig.channel = .instagram
        XCTAssertTrue(Spacing.conflicts(for: ig, among: [a], rules: data.spacing, accounts: data.accounts).isEmpty)
    }

    // MARK: Content gate
    func testGateBlocksHoldAndBannedClaimsAndWarnsVerify() {
        var data = MarketingData()
        data.claims = [Claim(app: "Sprout", kind: .banned, text: "changes your tone"), Claim(app: "Sprout", kind: .approved, text: "works in airplane mode")]
        data.prices = [PriceEntry(app: "Sprout", plan: "Founding", price: "$49")]
        var bad = idea("SP-001"); bad.brief = "It quietly CHANGES  your tone for you."
        let held = idea("SP-002", hold: true), verify = idea("SP-003", verify: true)
        var priced = idea("SP-004"); priced.brief = "Only $99 forever."
        data.ideas = [bad, held, verify, priced]
        let mk = { (id: String) in ScheduledItem(date: Date(), channel: .instagram, accountID: "instagram-sprout", ideaID: id, kind: .video) }
        XCTAssertFalse(data.schedule([mk("SP-001")]).isEmpty); XCTAssertTrue(data.schedule.isEmpty)
        XCTAssertFalse(data.schedule([mk("SP-002")], override: true).isEmpty, "HOLD cannot be overridden")
        XCTAssertFalse(data.schedule([mk("SP-003")]).isEmpty, "VERIFY needs a second look")
        XCTAssertTrue(data.schedule([mk("SP-003")], override: true).isEmpty); XCTAssertEqual(data.schedule.count, 1)
        XCTAssertEqual(TruthChecker.check(idea: priced, version: nil, data: data).first?.severity, .warn)
        XCTAssertTrue(data.schedule([mk("SP-005")]).keys.count == 1, "unknown idea")
        XCTAssertEqual(TruthChecker.matchedApproved(idea: idea(), data: data).count, 0)
        var ok = idea(); ok.hook = "It works in airplane mode"; XCTAssertEqual(TruthChecker.matchedApproved(idea: ok, data: data).count, 1)
    }

    // MARK: Posting and metrics
    func testMarkPostedLogsAndMovesIdea() {
        var data = MarketingData(); data.ideas = [idea()]
        let it = ScheduledItem(date: Date(), channel: .instagram, accountID: "instagram-sprout", ideaID: "SP-001", kind: .video)
        data.schedule([it])
        let e = data.markPosted(it.id, link: "https://x/1")!
        XCTAssertEqual(data.idea("SP-001")!.status, .posted); XCTAssertEqual(data.schedule[0].logID, e.id); XCTAssertEqual(data.log.count, 1)
        let r = ScheduledItem(date: Date(), channel: .instagram, accountID: "instagram-sprout", ideaID: "SP-001", kind: .mirrored, repost: 1)
        data.schedule([r]); data.markPosted(r.id, link: "https://x/2")
        XCTAssertEqual(data.idea("SP-001")!.status, .reposting)
    }
    func testDueWindows() {
        let e = PostLogEntry(date: d("2026-10-01T12:00:00Z"), channel: .x, accountID: "x-acmestudio", metrics: ["h24": Metrics(views: 5)])
        XCTAssertEqual(e.dueWindows(now: d("2026-10-09T12:00:00Z")), [.d7])
        XCTAssertEqual(e.dueWindows(now: d("2026-10-01T20:00:00Z")), [])
        XCTAssertEqual(e.dueWindows(now: d("2026-11-05T12:00:00Z")), [.d7, .d30])
    }

    // MARK: Postiz
    let latest = """
    {"accounts":[{"platform":"instagram","handle":"sprout","followers":24},{"platform":"linkedin","handle":"Sam Founder","followers":null}],
     "posts":[{"date":"2026-10-27T12:12:51+0000","platform":"instagram","account":"sprout","link":"https://www.instagram.com/reel/AAA/","type":"REELS","caption":"c","views":2,"likes":1,"comments":3,"shares":4,"saves":5,"reach":2},
              {"date":"2026-10-20T12:00:00+0000","platform":"instagram","account":"sprout","link":"https://www.instagram.com/reel/BBB/","type":"REELS","views":null,"likes":null,"comments":null,"shares":null,"saves":null}]}
    """.data(using: .utf8)!
    let comments = #"{"new_comments":[{"id":"ig:1","platform":"instagram","account":"sprout","post_link":"https://www.instagram.com/reel/AAA","author":"sam","text":"how?","created_at":"2026-10-27T13:00:00+0000"}]}"#.data(using: .utf8)!

    func testPostizImportWindowsLinksIdeaAndIsIdempotent() {
        var data = MarketingData(); data.ideas = [idea()]
        let sched = ScheduledItem(date: d("2026-10-27T12:00:00Z"), channel: .instagram, accountID: "instagram-sprout", ideaID: "SP-001", kind: .video)
        data.schedule([sched])
        let now = d("2026-10-28T20:00:00Z")   // 31 hours old: inside the 24h slot's tolerance
        let r = PostizImporter.apply(latest: latest, comments: comments, into: &data, now: now, calendar: cal)
        XCTAssertEqual(r.postsAdded, 2); XCTAssertEqual(r.linkedToSchedule, 1); XCTAssertEqual(r.commentsAdded, 1)
        let e = data.log.first { $0.link.contains("AAA") }!
        XCTAssertEqual(e.ideaID, "SP-001"); XCTAssertEqual(e.metrics["h24"]?.views, 2); XCTAssertEqual(e.metrics["latest"]?.reposts, 4); XCTAssertNil(e.metrics["d7"])
        XCTAssertEqual(data.log.first { $0.link.contains("BBB") }!.metrics.count, 0, "null numbers are not zeros")
        XCTAssertEqual(data.comments[0].ideaID, "SP-001"); XCTAssertEqual(data.followers.first?.count, 24)
        XCTAssertEqual(data.idea("SP-001")!.status, .posted)
        // Read again a day later: no duplicates, the 24h slot keeps its first reading, latest moves on.
        var bumped = String(data: latest, encoding: .utf8)!.replacingOccurrences(of: "\"views\":2,", with: "\"views\":50,")
        bumped = bumped.replacingOccurrences(of: "\"views\":2", with: "\"views\":50")
        let r2 = PostizImporter.apply(latest: bumped.data(using: .utf8), comments: comments, into: &data, now: d("2026-10-29T20:00:00Z"), calendar: cal)
        XCTAssertEqual(r2.postsAdded, 0); XCTAssertEqual(r2.commentsAdded, 0); XCTAssertEqual(data.log.count, 2)
        let e2 = data.log.first { $0.link.contains("AAA") }!
        XCTAssertEqual(e2.metrics["h24"]?.views, 2); XCTAssertEqual(e2.latest?.views, 50)
        XCTAssertEqual(PostizImporter.windowFor(age: 100), nil); XCTAssertEqual(PostizImporter.windowFor(age: 170), .d7)
    }

    // MARK: Scoreboard
    func testScoreboardFlagsDoubleTheAccountMedianAndUsesOneWindow() {
        var data = MarketingData(); data.ideas = [idea("SP-001"), idea("SP-002", hook: "Other")]
        func entry(_ n: Int, views: Int, idea: String = "SP-002", window: String = "d7") -> PostLogEntry {
            PostLogEntry(date: d("2026-10-0\(n)T12:00:00Z"), channel: .instagram, accountID: "instagram-sprout", ideaID: idea, kind: .video, link: "l\(n)", metrics: [window: Metrics(views: views)]) }
        data.log = [entry(1, views: 100), entry(2, views: 120), entry(3, views: 80), entry(4, views: 1000, idea: "SP-001"), entry(5, views: 9999, window: "h24")]
        let s = ScoreboardBuilder.build(data, window: "d7", calendar: cal)
        XCTAssertEqual(s.posts.count, 4, "the 24h number is not compared with 7 day numbers")
        XCTAssertEqual(s.doubleDown.map(\.ideaID), ["SP-001"]); XCTAssertEqual(s.best.first?.views, 1000); XCTAssertEqual(s.worst.first?.views, 80)
        XCTAssertEqual(s.byCategory.first?.key, "Tips"); XCTAssertEqual(s.byChannel.first?.posts, 4)
        XCTAssertEqual(s.accountMedianNow["instagram-sprout"], 110)
        XCTAssertEqual(ScoreboardBuilder.median([1, 2, 3, 4]), 2.5)
    }

    // MARK: Funnel, outreach
    func testFunnelAndAttribution() {
        var data = MarketingData(); let w = Weeks.start(of: d("2026-10-27T12:00:00Z"), calendar: cal)
        data.upsertFunnel(FunnelWeek(weekStart: w, app: "Sprout", visits: 1000, trialsStarted: 100, trialsActivated: 50, foundingSold: 7, paid: 5, revenue: 245))
        data.upsertFunnel(FunnelWeek(weekStart: w.addingTimeInterval(7 * 86400), app: "Sprout", visits: 500, trialsStarted: 20, trialsActivated: 10, foundingSold: 9, paid: 2, revenue: 98))
        data.upsertFunnel(FunnelWeek(weekStart: w, app: "Sprout", visits: 1000, trialsStarted: 100, trialsActivated: 50, foundingSold: 7, paid: 5, revenue: 245))
        XCTAssertEqual(data.funnel.count, 2)
        let s = FunnelMath.summary(data)
        XCTAssertEqual(s.visits, 1500); XCTAssertEqual(s.foundingSold, 9); XCTAssertEqual(s.foundingLeft, 41); XCTAssertEqual(s.revenue, 343); XCTAssertEqual(s.trialRate!, 0.08, accuracy: 0.0001)
        data.ideas = [idea()]; data.log = [PostLogEntry(id: "p1", date: Date(), channel: .instagram, accountID: "instagram-sprout", ideaID: "SP-001")]
        data.outreach = [OutreachItem(id: "o1", who: "u/sam")]
        data.conversions = [Conversion(app: "Sprout", kind: .paid, amount: 49, logID: "p1"), Conversion(app: "Sprout", kind: .founding, amount: 49, outreachID: "o1"), Conversion(app: "Sprout", kind: .trial)]
        let a = FunnelMath.attribution(data)
        XCTAssertEqual(a.count, 3); XCTAssertTrue(a.contains { $0.label.hasPrefix("Reddit outreach") }); XCTAssertEqual(a.first { $0.id == "unknown" }?.conversions, 1)
    }
    func testSkipListMatchesHandlesAndLinks() {
        var data = MarketingData(); data.skipList = [SkipEntry(handle: "@rivalapp")]
        XCTAssertTrue(data.outreachIsSkipped(OutreachItem(who: "@RivalApp"))); XCTAssertTrue(data.outreachIsSkipped(OutreachItem(who: "someone", link: "https://x.com/rivalapp/status/1")))
        XCTAssertFalse(data.outreachIsSkipped(OutreachItem(who: "@rivalappfan")))
        XCTAssertTrue(data.isSkipped(handle: "https://x.com/rivalapp"))
    }

    // MARK: Suggestions
    func items(_ body: String, _ data: MarketingData) -> [IntakeItem]? { if case .success(let i) = SuggestionIntake.parse(Data(body.utf8), data: data) { return i } else { return nil } }
    func reason(_ body: String, _ data: MarketingData) -> String? { if case .failure(let e) = SuggestionIntake.parse(Data(body.utf8), data: data) { return e.reason } else { return nil } }

    func testSuggestionsWaitThenApply() {
        var data = MarketingData()
        data.log = [PostLogEntry(id: "p1", date: Date(), channel: .x, accountID: "x-acmestudio", link: "https://x.com/a/status/1")]
        data.comments = [EngagementComment(id: "c1", channel: .instagram, accountID: "instagram-sprout", author: "sam", text: "how?")]
        let body = #"{"suggestions":[{"kind":"metricUpdate","post":"https://x.com/a/status/1/","window":"d7","metrics":{"views":900,"likes":12}},{"kind":"draftReply","comment":"c1","draft":"Turn Wi-Fi off first."}]}"#
        guard let it = items(body, data) else { return XCTFail("rejected") }
        let s = it.compactMap(\.suggestion); XCTAssertEqual(s.count, 2); XCTAssertEqual(it.map(\.info.status), ["pending", "pending"]); XCTAssertEqual(Set(it.map(\.info.id)).count, 2, "every response carries its id")
        data.suggestions = s
        XCTAssertNil(data.log[0].metrics["d7"], "nothing applies before approval"); XCTAssertEqual(data.comments[0].draft, "")
        for x in s { XCTAssertTrue(data.approve(suggestion: x.id)) }
        XCTAssertEqual(data.log[0].metrics["d7"]?.views, 900); XCTAssertEqual(data.comments[0].draft, "Turn Wi-Fi off first."); XCTAssertEqual(data.comments[0].status, .new)
        XCTAssertTrue(data.pendingSuggestions.isEmpty); XCTAssertEqual(data.suggestions.filter { $0.status == .approved }.count, 2, "history is kept")
        XCTAssertNotNil(data.suggestions[0].decidedAt)
        for bad in [#"{"kind":"metricUpdate","post":"nope","metrics":{"views":1}}"#, #"{"kind":"metricUpdate","post":"p1","metrics":{"views":-5}}"#, #"{"kind":"metricUpdate","post":"p1","metrics":{"views":1.5}}"#,
                    #"{"kind":"metricUpdate","post":"p1","metrics":{"price":1}}"#, #"{"kind":"metricUpdate","post":"p1","window":"y1","metrics":{"views":1}}"#,
                    #"{"kind":"draftReply","comment":"zz","draft":"x"}"#, #"{"kind":"sendReply","comment":"c1"}"#, "[]", "x"] { XCTAssertNotNil(reason(bad, data), bad) }
        // A repeat of a waiting suggestion is reported, not queued twice.
        data.suggestions = []; let first = items(body, data)!; data.suggestions = first.compactMap(\.suggestion)
        let again = items(body, data)!; XCTAssertTrue(again.allSatisfy { $0.suggestion == nil }); XCTAssertEqual(again.map(\.info.duplicateOf), first.map(\.info.id))
    }

    func testRejectUndoAndHistory() {
        var data = MarketingData(); data.comments = [EngagementComment(id: "c1", channel: .x, accountID: "x-acmestudio", author: "a", text: "t", draft: "old")]
        data.suggestions = [Suggestion(id: "a", kind: .draftReply, targetID: "c1", draft: "new"), Suggestion(id: "b", kind: .draftReply, targetID: "c1", draft: "other")]
        data.reject(suggestion: "b"); XCTAssertEqual(data.suggestions.first { $0.id == "b" }?.status, .rejected); XCTAssertEqual(data.comments[0].draft, "old")
        data.approve(suggestion: "a"); XCTAssertEqual(data.comments[0].draft, "new")
        XCTAssertTrue(data.undo(suggestion: "a")); XCTAssertEqual(data.comments[0].draft, "old"); XCTAssertEqual(data.suggestions.first { $0.id == "a" }?.status, .undone)
        XCTAssertFalse(data.undo(suggestion: "b"), "only approved ones can be undone")
        data.suggestions.append(Suggestion(id: "c", kind: .draftReply, targetID: "gone", draft: "x"))
        XCTAssertFalse(data.approve(suggestion: "c")); XCTAssertEqual(data.suggestions.last?.status, .failed); XCTAssertNotNil(data.suggestions.last?.result)
    }

    // MARK: Agent write access
    func testIdeaUpsertBatchNeverResetsWhatYouChanged() throws {
        var data = MarketingData()
        let rows = (1...279).map { #"{"id":"sp-\#(String(format: "%03d", $0))","app":"Sprout","category":"tips","language":"English","hook":"Hook \#($0)","storyBrief":"Brief","proof":"Proof","formats":["video","newHook"],"flags":["VERIFY"],"status":"ready"}"# }
        let body = #"{"kind":"ideaUpsert","ideas":["# + rows.joined(separator: ",") + "]}"
        let it = try XCTUnwrap(items(body, data)); XCTAssertEqual(it.count, 1, "the whole batch is one suggestion"); XCTAssertEqual(it[0].info.newIdeas, 279)
        data.suggestions = it.compactMap(\.suggestion)
        XCTAssertTrue(data.ideas.isEmpty, "waits for approval")
        XCTAssertTrue(data.approve(suggestion: data.suggestions[0].id)); XCTAssertEqual(data.ideas.count, 279)
        let i = data.idea("SP-007")!; XCTAssertEqual(i.status, .ready); XCTAssertTrue(i.verify); XCTAssertEqual(i.brief, "Brief"); XCTAssertEqual(i.versions.map(\.kind), [.video, .newHook])
        // You change things by hand, then the agent sends everything again.
        data.setStatus("SP-007", .recorded); data.ideas[data.ideas.firstIndex { $0.id == "SP-007" }!].verify = false; data.ideas[data.ideas.firstIndex { $0.id == "SP-007" }!].hook = "My own hook"
        let again = try XCTUnwrap(items(body.replacingOccurrences(of: "Brief", with: "Changed brief"), data)); XCTAssertEqual(again[0].info.newIdeas, 0)
        data.suggestions.append(again[0].suggestion!); data.approve(suggestion: again[0].suggestion!.id)
        let j = data.idea("SP-007")!; XCTAssertEqual(data.ideas.count, 279, "no duplicates"); XCTAssertEqual(j.status, .recorded); XCTAssertFalse(j.verify); XCTAssertEqual(j.hook, "My own hook"); XCTAssertEqual(j.brief, "Brief")
        // Undo takes the batch back out.
        let first = data.suggestions.first { $0.kind == .ideaUpsert && $0.status == .approved && ($0.ideas?.count ?? 0) == 279 && $0.undo?.created["ideas"]?.count == 279 }!
        XCTAssertTrue(data.undo(suggestion: first.id)); XCTAssertTrue(data.ideas.isEmpty)
        XCTAssertNotNil(reason(#"{"kind":"ideaUpsert","ideas":[{"id":"bad","hook":"x"}]}"#, data)); XCTAssertNotNil(reason(#"{"kind":"ideaUpsert","ideas":[{"id":"SP-001"}]}"#, data), "hook is required")
    }

    func testAgentInputCannotSmuggleAnIdOrALink() throws {
        var data = MarketingData(); data.ideas = [idea()]
        // Extra spellings of the id key must not change the id that was validated, or reach a file name.
        let it = try XCTUnwrap(items(#"{"kind":"ideaUpsert","ideas":[{"id":"SP-050","Idea Id":"../../etc/passwd","idea_id":"../x","code":"..","hook":"Safe hook"}]}"#, data)?.first?.suggestion)
        XCTAssertEqual(it.ideas?.map(\.id), ["SP-050"])
        XCTAssertFalse(RecordingQueue.fileName(Idea(id: "../../evil/x", app: "A", hook: "h")).contains("/")); XCTAssertFalse(RecordingQueue.fileName(Idea(id: "../../evil/x", app: "A", hook: "h")).contains(".."))
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "httpx://example.com", "http://", "https:///nohost", "tel:123", "x-apple.systempreferences:", "ftp://example.com/a", "//example.com", "example.com"] {
            XCTAssertNil(webURL(bad), bad)
            XCTAssertNotNil(reason(#"{"kind":"comment","platform":"x","account":"@acmestudio","text":"hi","url":"\#(bad)"}"#, data), "comment url \(bad)")
            XCTAssertNotNil(reason(#"{"kind":"comment","platform":"x","account":"@acmestudio","text":"hi","postLink":"\#(bad)"}"#, data), "postLink \(bad)")
            XCTAssertNotNil(reason(#"{"kind":"outreachItem","platform":"x","person":"a","url":"\#(bad)"}"#, data), "outreach \(bad)")
            XCTAssertNotNil(reason(#"{"kind":"postRecord","account":"@acmestudio","link":"\#(bad)"}"#, data), "post link \(bad)")
        }
        XCTAssertNotNil(webURL("https://x.com/a/status/1")); XCTAssertNotNil(webURL("HTTP://Example.com/p?q=1"))
    }

    func testIdeaFlagNeedsAReasonAndCanClear() throws {
        var data = MarketingData(); data.ideas = [idea()]
        XCTAssertNotNil(reason(#"{"kind":"ideaFlag","ideaId":"SP-001","flag":"HOLD"}"#, data), "a reason is required")
        XCTAssertNotNil(reason(#"{"kind":"ideaFlag","ideaId":"SP-001","flag":"STOP","reason":"x"}"#, data)); XCTAssertNotNil(reason(#"{"kind":"ideaFlag","ideaId":"SP-999","flag":"HOLD","reason":"x"}"#, data))
        let s = try XCTUnwrap(items(#"{"kind":"ideaFlag","ideaId":"sp-001","flag":"hold","reason":"Pricing changed"}"#, data)?.first?.suggestion); data.suggestions = [s]
        data.approve(suggestion: s.id); XCTAssertTrue(data.idea("SP-001")!.hold); XCTAssertTrue(data.idea("SP-001")!.note.contains("Pricing changed"))
        let c = try XCTUnwrap(items(#"{"kind":"ideaFlag","ideaId":"SP-001","flag":"HOLD","set":false,"reason":"Checked"}"#, data)?.first?.suggestion); data.suggestions.append(c)
        data.approve(suggestion: c.id); XCTAssertFalse(data.idea("SP-001")!.hold)
        data.undo(suggestion: c.id); XCTAssertTrue(data.idea("SP-001")!.hold)
    }

    func testTruthClaimsAndPrices() throws {
        var data = MarketingData()
        let a = try XCTUnwrap(items(#"{"kind":"truthClaim","app":"Sprout","text":"Changes your tone","type":"banned","note":"No"}"#, data)?.first?.suggestion)
        let b = try XCTUnwrap(items(#"{"kind":"truthPrice","app":"Sprout","plan":"Founding 50","price":"$49 once","code":"FOUND50"}"#, data)?.first?.suggestion)
        data.suggestions = [a, b]; data.approveAllPending()
        XCTAssertEqual(data.claims.first?.kind, .banned); XCTAssertEqual(data.prices.first?.currency, "USD"); XCTAssertEqual(data.prices.first?.code, "FOUND50")
        XCTAssertTrue(TruthChecker.check(idea: Idea(id: "SP-001", app: "Sprout", hook: "It changes your tone"), version: nil, data: data).contains { $0.severity == .block }, "the new claim is enforced")
        // Same price again is fine; a different price for the same plan is not applied silently.
        let same = try XCTUnwrap(items(#"{"kind":"truthPrice","app":"Sprout","plan":"Founding 50","price":"$49 once","code":"FOUND50"}"#, data)?.first?.suggestion)
        let other = try XCTUnwrap(items(#"{"kind":"truthPrice","app":"Sprout","plan":"Founding 50","price":"$99"}"#, data)?.first?.suggestion)
        data.suggestions += [same, other]; XCTAssertTrue(data.approve(suggestion: same.id)); XCTAssertFalse(data.approve(suggestion: other.id)); XCTAssertEqual(data.prices.count, 1)
        XCTAssertNotNil(reason(#"{"kind":"truthClaim","app":"V","text":"x","type":"maybe"}"#, data)); XCTAssertNotNil(reason(#"{"kind":"truthPrice","app":"V","plan":"p","price":"1","currency":"dollars"}"#, data))
    }

    func testOutreachCommentAndReplyByUrl() throws {
        var data = MarketingData(); data.skipList = [SkipEntry(handle: "@rivalapp")]
        XCTAssertNotNil(reason(#"{"kind":"outreachItem","platform":"x","person":"@rivalapp","action":"dm"}"#, data), "competitors are not even queued")
        XCTAssertNotNil(reason(#"{"kind":"outreachItem","platform":"mastodon","person":"a"}"#, data))
        let o = try XCTUnwrap(items(#"{"kind":"outreachItem","platform":"reddit","url":"https://reddit.com/r/macapps/1","person":"u/sam","action":"thread","draft":"Hi","app":"Sprout"}"#, data)?.first?.suggestion)
        let cm = try XCTUnwrap(items(#"{"kind":"comment","platform":"x","account":"@acmestudio","postLink":"https://x.com/a/status/1","author":"kai","text":"Does it work offline?","url":"https://x.com/kai/status/9"}"#, data))
        let cid = try XCTUnwrap(cm[0].info.commentId)
        // The reply can target the comment before it is approved, by id or by url.
        data.suggestions = [o, cm[0].suggestion!]
        let r1 = try XCTUnwrap(items(#"{"kind":"draftReply","comment":"https://x.com/kai/status/9","draft":"Yes, fully."}"#, data)?.first?.suggestion)
        XCTAssertEqual(r1.targetID, cid); data.suggestions.append(r1)
        XCTAssertNotNil(reason(#"{"kind":"draftReply","comment":"https://x.com/nobody/status/1","draft":"x"}"#, data))
        XCTAssertEqual(data.approveAllPending().failed, 0)
        XCTAssertEqual(data.outreach.first?.status, .todo); XCTAssertEqual(data.outreach.first?.mode, .thread)
        XCTAssertEqual(data.comments.first?.id, cid); XCTAssertEqual(data.comments.first?.draft, "Yes, fully."); XCTAssertEqual(data.comments.first?.accountID, "x-acmestudio"); XCTAssertEqual(data.comments.first?.status, .new)
        // Sending the same comment again gives the same id and no duplicate.
        let dup = try XCTUnwrap(items(#"{"kind":"comment","platform":"x","account":"@acmestudio","author":"kai","text":"Does it work offline?","url":"https://x.com/kai/status/9"}"#, data)); XCTAssertNil(dup[0].suggestion); XCTAssertEqual(dup[0].info.duplicateOf, cid)
        XCTAssertNotNil(reason(#"{"kind":"comment","platform":"x","account":"@nobody","text":"x"}"#, data))
    }

    func testScheduleSuggestionRunsTheSameChecks() throws {
        var data = MarketingData(); data.ideas = [idea("SP-001"), idea("SP-002", hold: true), idea("SP-003", verify: true)]
        data.claims = [Claim(app: "Sprout", kind: .banned, text: "nonexistent phrase")]
        data.schedule = [ScheduledItem(date: d("2026-11-03T15:00:00Z"), channel: .x, accountID: "x-sprout", ideaID: "SP-001", kind: .text)]
        let body = { (id: String, acct: String, ch: String, at: String) in #"{"kind":"scheduleSuggestion","ideaId":"\#(id)","channel":"\#(ch)","account":"\#(acct)","datetime":"\#(at)","version":"text"}"# }
        XCTAssertEqual(SuggestionIntake.parse(Data(body("SP-002", "@acmestudio", "x", "2026-11-04T15:00:00Z").utf8), data: data).failureChecks.first?.hasPrefix("block:"), true, "HOLD blocks and is reported")
        let near = try XCTUnwrap(items(body("SP-001", "@acmestudio", "x", "2026-11-03T17:00:00Z"), data)?.first)
        XCTAssertTrue(near.info.checks?.contains { $0.hasPrefix("warn:") && $0.contains("hours") } == true, "X spacing is reported: \(near.info.checks ?? [])")
        let verify = try XCTUnwrap(items(body("SP-003", "@founder", "x", "2026-11-09T15:00:00Z"), data)?.first); XCTAssertTrue(verify.info.checks?.contains { $0.contains("VERIFY") } == true)
        XCTAssertNotNil(reason(body("SP-001", "@acmestudio", "x", "tomorrow"), data)); XCTAssertNotNil(reason(body("SP-001", "@nobody", "x", "2026-11-03T15:00:00Z"), data)); XCTAssertNotNil(reason(body("SP-009", "@acmestudio", "x", "2026-11-03T15:00:00Z"), data))
        let ok = try XCTUnwrap(items(body("SP-001", "@founder", "x", "2026-11-12T15:00:00Z"), data)?.first?.suggestion); data.suggestions = [ok]
        XCTAssertEqual(data.schedule.count, 1, "waits for approval"); XCTAssertTrue(data.approve(suggestion: ok.id)); XCTAssertEqual(data.schedule.count, 2); XCTAssertEqual(data.schedule.last?.accountID, "x-founder")
        data.undo(suggestion: ok.id); XCTAssertEqual(data.schedule.count, 1)
        // If you put it on HOLD between the suggestion and your approval, approving does not schedule it.
        data.suggestions = [ok]; data.suggestions[0].state = nil; data.ideas[0].hold = true; XCTAssertFalse(data.approve(suggestion: ok.id)); XCTAssertEqual(data.schedule.count, 1)
    }

    func testPostRecordAddsXPostsAndTheNewAccount() throws {
        var data = MarketingData(); data.ideas = [idea()]
        XCTAssertNotNil(data.account("x-founder"), "@founder is tracked"); XCTAssertEqual(data.resolveAccount("@founder")?.channel, .x)
        data.schedule = [ScheduledItem(date: Date().addingTimeInterval(-3600), channel: .x, accountID: "x-founder", ideaID: "SP-001", kind: .text)]
        let body = #"{"kind":"postRecord","account":"@founder","link":"https://x.com/founder/status/5","text":"Dictated this on a plane","ideaId":"SP-001","version":"text","postedAt":"\#(ISO8601DateFormatter().string(from: Date().addingTimeInterval(-1800)))"}"#
        let s = try XCTUnwrap(items(body, data)?.first?.suggestion); data.suggestions = [s]
        XCTAssertTrue(data.log.isEmpty); XCTAssertTrue(data.approve(suggestion: s.id))
        let e = data.log[0]; XCTAssertEqual(e.accountID, "x-founder"); XCTAssertEqual(e.kind, .text); XCTAssertEqual(e.caption, "Dictated this on a plane"); XCTAssertEqual(data.idea("SP-001")?.status, .posted); XCTAssertEqual(data.schedule[0].status, .posted)
        let again = try XCTUnwrap(items(body, data)); XCTAssertNil(again[0].suggestion, "the same link is not added twice")
        XCTAssertNotNil(reason(#"{"kind":"postRecord","account":"@nobody","link":"https://x.com/1"}"#, data)); XCTAssertNotNil(reason(#"{"kind":"postRecord","account":"@acmestudio","link":"not a link"}"#, data))
        data.undo(suggestion: s.id); XCTAssertTrue(data.log.isEmpty); XCTAssertEqual(data.schedule[0].status, .scheduled); XCTAssertEqual(data.idea("SP-001")?.status, .ready)
    }

    func testAccountsDocAndUnknownIsNotZero() throws {
        var data = MarketingData(); data.ideas = [idea()]
        data.followers = [FollowerPoint(accountID: "x-acmestudio", weekStart: d("2026-10-19T00:00:00Z"), count: 100), FollowerPoint(accountID: "x-acmestudio", weekStart: d("2026-10-26T00:00:00Z"), count: 112)]
        data.log = [PostLogEntry(date: Date(), channel: .x, accountID: "x-acmestudio", metrics: ["d7": Metrics(views: 100)]), PostLogEntry(date: Date(), channel: .x, accountID: "x-acmestudio", metrics: ["d7": Metrics(views: 300)])]
        let j = try XCTUnwrap(JSONSerialization.jsonObject(with: MarketingFeed.document("accounts", data: data)!) as? [String: Any])
        let rows = try XCTUnwrap((j["data"] as? [String: Any])?["accounts"] as? [[String: Any]]); XCTAssertEqual(rows.count, data.accounts.count)
        let x = try XCTUnwrap(rows.first { $0["id"] as? String == "x-acmestudio" }); XCTAssertEqual(x["followers"] as? Int, 112); XCTAssertEqual(x["followersChange"] as? Int, 12); XCTAssertEqual(x["medianViews7d"] as? Double, 200)
        XCTAssertNil(rows.first { $0["id"] as? String == "tiktok" }?["followers"], "no count is not zero")
        // Postiz zeros in the first day are unknown; later zeros are real.
        let now = Date(); let iso = ISO8601DateFormatter()
        func feed(_ hoursAgo: Double) -> Data { Data(#"{"accounts":[],"posts":[{"date":"\#(iso.string(from: now.addingTimeInterval(-hoursAgo * 3600)))","platform":"instagram","account":"sprout","link":"https://www.instagram.com/reel/Z\#(Int(hoursAgo))/","views":0,"likes":0,"comments":0,"shares":0,"saves":0}]}"#.utf8) }
        var m = MarketingData(); PostizImporter.apply(latest: feed(2), comments: nil, into: &m, now: now); PostizImporter.apply(latest: feed(30), comments: nil, into: &m, now: now)
        XCTAssertNil(m.log.first { $0.link.hasSuffix("Z2/") }?.latest, "just posted: unknown")
        XCTAssertEqual(m.log.first { $0.link.hasSuffix("Z30/") }?.latest?.views, 0, "a day later a zero is a real zero")
        let doc = String(decoding: MarketingFeed.document("index", data: data)!, as: UTF8.self); XCTAssertTrue(doc.contains("unknown, never zero"))
    }

    func testSuggestionsDocListsEveryStatusWithTimestamps() throws {
        var data = MarketingData(); data.comments = [EngagementComment(id: "c1", channel: .x, accountID: "x-acmestudio", author: "a", text: "t")]
        data.suggestions = [Suggestion(id: "a", kind: .draftReply, targetID: "c1", draft: "x"), Suggestion(id: "b", kind: .draftReply, targetID: "c1", draft: "y"), Suggestion(id: "c", kind: .draftReply, targetID: "c1", draft: "z")]
        data.approve(suggestion: "a"); data.reject(suggestion: "b")
        let j = try XCTUnwrap(JSONSerialization.jsonObject(with: MarketingFeed.document("suggestions", data: data)!) as? [String: Any]); let doc = try XCTUnwrap(j["data"] as? [String: Any])
        let rows = try XCTUnwrap(doc["suggestions"] as? [[String: Any]]); XCTAssertEqual(Set(rows.compactMap { $0["status"] as? String }), ["approved", "rejected", "pending"]); XCTAssertEqual(doc["pending"] as? Int, 1)
        XCTAssertNotNil(rows.first { $0["id"] as? String == "a" }?["decidedAt"]); XCTAssertNil(rows.first { $0["id"] as? String == "c" }?["decidedAt"]); XCTAssertNotNil(rows.first?["receivedAt"])
        let only = try XCTUnwrap(JSONSerialization.jsonObject(with: MarketingFeed.document("suggestions", data: data, query: ["status": "rejected"])!) as? [String: Any]); XCTAssertEqual(((only["data"] as? [String: Any])?["suggestions"] as? [Any])?.count, 1)
    }

    // MARK: Store
    func testStorePersistsAndKeepsUnreadableFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("marketing.json")
        let s = MarketingStore(url: url); s.update { $0.ideas = [self.idea()] }
        XCTAssertEqual(MarketingStore(url: url).snapshot.ideas.count, 1)
        try Data("{broken".utf8).write(to: url)
        let s2 = MarketingStore(url: url)
        XCTAssertNotNil(s2.loadNote); XCTAssertTrue(s2.snapshot.ideas.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix("marketing.unreadable-") })
    }

    // MARK: Feed and server
    func testFeedDocumentsAreReadOnlyJSON() throws {
        var data = MarketingData(); data.ideas = [idea()]
        for n in MarketingFeed.names {
            let j = try XCTUnwrap(MarketingFeed.document(n, data: data), n)
            let o = try XCTUnwrap(try JSONSerialization.jsonObject(with: j) as? [String: Any], n)
            XCTAssertEqual(o["readOnly"] as? Bool, true); XCTAssertNotNil(o["generatedAt"])
        }
        XCTAssertNil(MarketingFeed.document("secrets", data: data))
        let q = try XCTUnwrap(try JSONSerialization.jsonObject(with: MarketingFeed.document("queue", data: data)!) as? [String: Any])
        XCTAssertTrue(String(describing: q["data"]!).contains("SP-001_dictate-in-airplane-mode_take1.mov"))
    }

    func testServerRequiresTokenAndOnlyAcceptsSuggestionsWhenOn() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MarketingStore(url: dir.appendingPathComponent("m.json"))
        store.update { $0.ideas = [self.idea()]; $0.comments = [EngagementComment(id: "c1", channel: .x, accountID: "x-acmestudio", author: "a", text: "t")] }
        let on = Flag(); let server = FeedServer(store: store, token: { "tok123" }, acceptSuggestions: { on.value })
        let port = UInt16.random(in: 20000...40000); try server.start(port: port)
        defer { server.stop() }
        try await Task.sleep(nanoseconds: 400_000_000)
        func call(_ path: String, method: String = "GET", token: String? = "tok123", body: String? = nil, viaQuery: Bool = false) async throws -> (Int, String) {
            var u = "http://127.0.0.1:\(port)\(path)"; if viaQuery, let token { u += "?token=\(token)" }
            var r = URLRequest(url: URL(string: u)!); r.httpMethod = method; r.timeoutInterval = 5
            if let token, !viaQuery { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            if let body { r.httpBody = Data(body.utf8); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
            let (d, resp) = try await URLSession(configuration: .ephemeral).data(for: r)
            return ((resp as! HTTPURLResponse).statusCode, String(data: d, encoding: .utf8) ?? "")
        }
        var (s, _) = try await call("/v1/ideas", token: nil); XCTAssertEqual(s, 401)
        (s, _) = try await call("/v1/ideas", token: "wrong"); XCTAssertEqual(s, 401)
        for _ in 0..<25 { _ = try await call("/v1/ideas", token: "guess") }          // a stranger hammering bad tokens...
        (s, _) = try await call("/v1/ideas", token: "guess"); XCTAssertEqual(s, 429)
        (s, _) = try await call("/v1/index"); XCTAssertEqual(s, 200, "...must not lock the owner out")
        var body = ""; (s, body) = try await call("/v1/ideas"); XCTAssertEqual(s, 200); XCTAssertTrue(body.contains("SP-001"))
        (s, _) = try await call("/v1/index", viaQuery: true); XCTAssertEqual(s, 200)
        (s, _) = try await call("/v1/nothing"); XCTAssertEqual(s, 404)
        (s, _) = try await call("/v1/ideas", method: "DELETE"); XCTAssertEqual(s, 405)
        (s, _) = try await call("/v1/ideas", method: "POST", body: "{}"); XCTAssertEqual(s, 405)
        let sug = #"{"kind":"draftReply","comment":"c1","draft":"Hi"}"#
        (s, _) = try await call("/v1/suggestions", method: "POST", body: sug); XCTAssertEqual(s, 403, "off by default")
        XCTAssertTrue(store.snapshot.pendingSuggestions.isEmpty)
        on.value = true
        (s, body) = try await call("/v1/suggestions", method: "POST", body: sug); XCTAssertEqual(s, 202); XCTAssertTrue(body.contains("\"id\""), "the response returns the suggestion id")
        (s, body) = try await call("/v1/suggestions"); XCTAssertEqual(s, 200); XCTAssertTrue(body.contains("pending")); (s, _) = try await call("/v1/accounts"); XCTAssertEqual(s, 200)
        XCTAssertEqual(store.snapshot.pendingSuggestions.count, 1); XCTAssertEqual(store.snapshot.comments[0].draft, "", "queued, not applied")
        (s, _) = try await call("/v1/suggestions", method: "POST", body: #"{"kind":"draftReply","comment":"nope","draft":"x"}"#); XCTAssertEqual(s, 422)
        do { (s, _) = try await call("/v1/suggestions", method: "POST", body: String(repeating: "x", count: 1_100_000)); XCTAssertEqual(s, 413) } catch { /* the server hung up on an oversized upload */ }
        (s, _) = try await call("/v1/suggestions", method: "POST", body: String(repeating: "x", count: 70_000)); XCTAssertEqual(s, 422, "a large but allowed body is read, then refused as invalid")
    }
}
final class Flag: @unchecked Sendable { private let l = NSLock(); private var v = false; var value: Bool { get { l.lock(); defer { l.unlock() }; return v } set { l.lock(); v = newValue; l.unlock() } } }
extension Result where Failure == SuggestionRejection { var failureChecks: [String] { if case .failure(let e) = self { return e.checks } else { return [] } } }

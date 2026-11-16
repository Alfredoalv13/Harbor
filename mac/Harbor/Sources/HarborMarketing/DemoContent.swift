import Foundation

/// Invented but realistic content for showing the Marketing hub to someone else. Dates are relative to `now`, so a demo is never stale.
/// Nothing here is real: prices, claims, numbers and people are placeholders.
public enum DemoContent {
    public static func make(now: Date = Date(), calendar: Calendar = .current) -> MarketingData {
        var d = MarketingData()
        func at(_ day: Double, hour: Int = 12) -> Date {
            let base = calendar.startOfDay(for: now.addingTimeInterval(day * 86400))
            return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
        }
        var seed: UInt64 = 42
        func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double((seed >> 33) % 1000) / 1000 }

        // Ideas: id, hook, category, language, status, verify, hold
        let rows: [(String, IdeaCategory, Language, IdeaStatus, Bool, Bool)] = [
            ("Dictate a client update in airplane mode", .tip, .en, .reposting, false, false),
            ("Stop structuring your idea first. Dump it, then let AI structure it", .ai, .en, .posted, false, false),
            ("Why Wi-Fi off is the whole point", .myth, .en, .posted, false, false),
            ("Founding 50 is open", .promo, .en, .reposting, false, false),
            ("Cómo dictar sin enviar tu voz a ningún lado", .howto, .es, .posted, false, false),
            ("Three words that make dictation punctuate itself", .tip, .en, .edited, false, false),
            ("Dictation vs typing: the 60 second test", .comparison, .en, .recorded, false, false),
            ("You do not need to speak slowly", .myth, .en, .ready, false, false),
            ("Reply to a long email by talking for 20 seconds", .howto, .en, .ready, false, false),
            ("Dictar en español con acento, sin problema", .tip, .es, .ready, false, false),
            ("Your voice never leaves the Mac. Here is the proof", .promo, .en, .ready, true, false),
            ("Built-in dictation vs Lumen", .comparison, .en, .idea, false, true),
            ("Turn a voice memo into a project brief", .ai, .en, .idea, false, false),
            ("The one setting that doubles your accuracy", .tip, .en, .idea, true, false),
            ("Meeting notes without a meeting bot", .howto, .en, .idea, false, false),
            ("Dictation is not just for people who cannot type", .myth, .en, .idea, false, false),
            ("Cinco atajos de teclado para dictar más rápido", .tip, .es, .idea, false, false),
            ("Write your newsletter on a walk", .howto, .en, .idea, false, false),
            ("Offline AI cleanup, explained in 30 seconds", .ai, .en, .idea, true, false),
            ("What 49 dollars buys you, once", .promo, .en, .idea, false, true),
            ("Hold a key, talk, release", .tip, .en, .ready, false, false),
            ("Why your voice notes never get used", .myth, .en, .idea, false, false),
            ("Del audio al correo en diez segundos", .howto, .es, .idea, false, false),
            ("Three apps I deleted after switching to voice", .comparison, .en, .idea, false, false),
        ]
        let brief = "Open on the problem in one sentence. Show it happening on screen, no cuts. Say the payoff out loud, then show the result landing in the app. End with one line and no hard sell."
        for (n, r) in rows.enumerated() {
            let id = String(format: "LU-%03d", n + 1)
            var i = Idea(id: id, app: "Lumen", category: r.1, language: r.2, hook: r.0, brief: brief, proof: r.1 == .promo ? "Pricing page on screen" : "Menu bar and the text appearing live",
                         status: r.3, verify: r.4, hold: r.5, createdAt: at(-50), updatedAt: at(-3))
            if [.recorded, .edited, .posted, .reposting].contains(r.3) {
                i.versions = [IdeaVersion(kind: .video, state: .made)]
                i.takes = [Take(n: 1, file: "\(id)_raw_take1.mov", at: at(-30))]
            }
            if r.3 == .reposting { i.versions += [IdeaVersion(kind: .mirrored, state: .made), IdeaVersion(kind: .newHook, state: .planned, hook: "Nobody told me dictation got this good"), IdeaVersion(kind: .text, state: .planned, text: "I stopped typing my first drafts. Here is what changed.")] }
            if r.3 == .ready { i.queueRank = i.id == "LU-009" ? 0 : nil }
            d.ideas.append(i)
        }
        d.apps = [AppInfo(prefix: "LU", name: "Lumen")]

        // Posts in the last six weeks across channels, with numbers at the marks they have reached.
        let acct = ["instagram-lumen": 140.0, "x-acmestudio": 90.0, "x-lumen": 60.0, "linkedin-founder": 220.0, "youtube-shorts": 300.0, "tiktok": 180.0]
        let channels: [String: Channel] = ["instagram-lumen": .instagram, "x-acmestudio": .x, "x-lumen": .x, "linkedin-founder": .linkedin, "youtube-shorts": .youtube, "tiktok": .tiktok]
        let ideasPosted = ["LU-001", "LU-002", "LU-003", "LU-004", "LU-005"]
        var n = 0
        for day in stride(from: -42.0, through: -1.0, by: 1.5) {
            for (a, base) in acct.sorted(by: { $0.key < $1.key }) where rnd() < 0.42 {
                n += 1
                let idea = ideasPosted[Int(rnd() * 5) % 5]
                let kind: FormatKind = channels[a] == .x || channels[a] == .linkedin ? (rnd() < 0.5 ? .text : .image) : .video
                let boost = rnd() < 0.09 ? 6 + rnd() * 5 : 0.5 + rnd() * 1.2
                let v7 = Int(base * boost), age = -day
                var m: [String: Metrics] = [:]
                func met(_ views: Int) -> Metrics { Metrics(views: views, likes: views / 22, replies: views / 160, reposts: views / 90, saves: channels[a] == .instagram || channels[a] == .tiktok ? views / 60 : nil,
                                                          profileVisits: views / 40, linkClicks: views / 130, follows: views / 300, at: at(day + 1)) }
                if age >= 1 { m["h24"] = met(v7 / 3) }
                if age >= 7 { m["d7"] = met(v7) }
                if age >= 30 { m["d30"] = met(Int(Double(v7) * 1.6)) }
                m["latest"] = met(Int(Double(v7) * (age >= 7 ? 1.2 : 0.5)))
                if a.hasPrefix("x-") { /* X numbers are entered by hand, so some are missing */ if rnd() < 0.3 { m["d7"] = nil } }
                d.log.append(PostLogEntry(id: "demo-p\(n)", date: at(day, hour: 9 + Int(rnd() * 9)), channel: channels[a]!, accountID: a, ideaID: idea, kind: kind,
                                          link: "https://example.com/post/\(n)", postedBy: a == "instagram-lumen" && rnd() < 0.5 ? "Postiz" : "Me", source: .manual, metrics: m))
            }
        }

        // Calendar: the next six weeks, with an X pair kept four hours apart and a repost series.
        let plan = RepostPlanner.plan(idea: d.ideas[0], first: at(2, hour: 10), channel: .instagram, accountID: "instagram-lumen", existing: [], data: d, calendar: calendar)
        d.schedule = plan.map(\.item)
        let sched: [(Double, Int, Channel, String, String, FormatKind)] = [
            (1, 9, .x, "x-acmestudio", "LU-003", .text), (1, 13, .x, "x-lumen", "LU-002", .text), (3, 11, .linkedin, "linkedin-founder", "LU-002", .text),
            (4, 12, .tiktok, "tiktok", "LU-001", .video), (4, 18, .youtube, "youtube-shorts", "LU-001", .video), (6, 10, .instagram, "instagram-lumen", "LU-005", .video),
            (8, 9, .x, "x-acmestudio", "LU-004", .text), (8, 13, .x, "x-lumen", "LU-004", .text), (11, 10, .linkedin, "linkedin-founder", "LU-004", .text), (14, 12, .instagram, "instagram-lumen", "LU-003", .mirrored)]
        for (day, hr, ch, a, id, k) in sched { d.schedule.append(ScheduledItem(date: at(day, hour: hr), channel: ch, accountID: a, ideaID: id, kind: k)) }
        d.schedule.sort { $0.date < $1.date }

        // Comments, outreach, skip list
        let drafts = ["Yes, Spanish works the same way, with the same offline model.", "It does not rewrite anything. It writes what you say, with punctuation.", ""]
        let texts = ["Does this work in Spanish too?", "Does it change how my sentences sound?", "Price? Is it a subscription?", "Works on Intel Macs?", "Love the airplane mode demo"]
        for (k, t) in texts.enumerated() {
            let p = d.log.filter { $0.channel == .instagram }.dropFirst(k).first
            d.comments.append(EngagementComment(id: "demo-c\(k)", channel: k == 3 ? .x : .instagram, accountID: k == 3 ? "x-acmestudio" : "instagram-lumen", author: ["sam_writes", "lauramendez", "devon.codes", "kai_ops", "mira"][k],
                                                text: t, link: "", postLink: p?.link ?? "", date: at(-Double(k) * 0.4, hour: 8 + k), ideaID: p?.ideaID, draft: k < 2 ? drafts[k] : "", status: k == 4 ? .replied : .new, handledAt: k == 4 ? at(-1) : nil))
        }
        d.outreach = [
            OutreachItem(id: "demo-o1", platform: .reddit, who: "Anyone know offline dictation for Mac?", link: "https://reddit.com/r/macapps/comments/demo1", foundAt: at(-1), problem: "Wants dictation that works without internet", mode: .thread, draft: "I use Lumen for that. It runs on the Mac, so Wi-Fi off is fine.", status: .todo, app: "Lumen"),
            OutreachItem(id: "demo-o2", platform: .x, who: "@writerlife_jo", link: "https://x.com/writerlife_jo/status/1", foundAt: at(-3), problem: "Hates typing first drafts", mode: .dm, draft: "Saw your post about first drafts. Want to try talking them instead?", status: .sent, app: "Lumen"),
            OutreachItem(id: "demo-o3", platform: .reddit, who: "Voice typing mangles my accent", link: "https://reddit.com/r/Spanish/comments/demo3", foundAt: at(-6), problem: "Accent recognition", mode: .thread, draft: "Spanish is supported, including accented speech.", status: .replied, app: "Lumen"),
            OutreachItem(id: "demo-o4", platform: .x, who: "@rivalapp", link: "https://x.com/rivalapp", foundAt: at(-2), problem: "Competitor account", mode: .dm, status: .todo, app: "Lumen")]
        d.skipList = [SkipEntry(id: "demo-k1", handle: "@rivalapp", note: "Direct competitor. Never contact."), SkipEntry(id: "demo-k2", handle: "@dictatepro", note: "Competitor")]

        // Funnel, conversions, followers
        for w in 0..<8 {
            let ws = Weeks.start(of: at(-7 * Double(7 - w)), calendar: calendar), g = Double(w)
            d.funnel.append(FunnelWeek(weekStart: ws, app: "Lumen", visits: Int(620 + g * 140 + rnd() * 80), trialsStarted: Int(48 + g * 9), trialsActivated: Int(24 + g * 5), foundingSold: min(50, 2 + w * 4 + (w > 5 ? 1 : 0)), paid: Int(2 + g * 1.4), revenue: Double(Int(2 + g * 1.4) * 49)))
        }
        d.conversions = [Conversion(id: "demo-v1", date: at(-2), app: "Lumen", kind: .founding, amount: 49, logID: "demo-p3"), Conversion(id: "demo-v2", date: at(-4), app: "Lumen", kind: .paid, amount: 49, outreachID: "demo-o3"),
                         Conversion(id: "demo-v3", date: at(-5), app: "Lumen", kind: .trial), Conversion(id: "demo-v4", date: at(-9), app: "Lumen", kind: .founding, amount: 49, logID: "demo-p3")]
        if d.log.count > 3 { d.conversions[0].logID = d.log[3].id; d.conversions[3].logID = d.log[3].id }
        for (a, start, step) in [("instagram-lumen", 18, 6), ("x-acmestudio", 140, 11), ("x-lumen", 60, 7), ("linkedin-founder", 410, 9), ("youtube-shorts", 12, 4), ("tiktok", 25, 8)] {
            for w in 0..<8 { d.followers.append(FollowerPoint(accountID: a, weekStart: Weeks.start(of: at(-7 * Double(7 - w)), calendar: calendar), count: start + w * step + Int(rnd() * 4))) }
        }

        // Product truth
        d.claims = [Claim(id: "demo-a1", app: "Lumen", kind: .approved, text: "Works in airplane mode, Wi-Fi off"), Claim(id: "demo-a2", app: "Lumen", kind: .approved, text: "Your voice stays on your Mac"),
                    Claim(id: "demo-a3", app: "Lumen", kind: .approved, text: "Dictate in English and Spanish"), Claim(id: "demo-b1", app: "Lumen", kind: .banned, text: "Changes your tone", note: "It transcribes and cleans up. It does not rewrite."),
                    Claim(id: "demo-b2", app: "Lumen", kind: .banned, text: "100% accurate", note: "Never promise accuracy.")]
        d.prices = [PriceEntry(id: "demo-r1", app: "Lumen", plan: "Founding 50 (demo price)", price: "$49 once", note: "Placeholder"), PriceEntry(id: "demo-r2", app: "Lumen", plan: "Standard (demo price)", price: "$79 once", note: "Placeholder")]
        d.suggestions = [Suggestion(id: "demo-s1", kind: .draftReply, receivedAt: at(0), targetID: "demo-c2", draft: "It is a one-time purchase, no subscription. Founding 50 members get the lowest price.", note: "From the agent")]
        d.lastPostizImport = nil
        return d
    }
}

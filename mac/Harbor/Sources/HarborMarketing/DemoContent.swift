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
            ("Water on a schedule, not on a hunch", .tip, .en, .reposting, false, false),
            ("Snap a leaf, get a care tip in ten seconds", .ai, .en, .posted, false, false),
            ("Why overwatering kills more plants than neglect", .myth, .en, .posted, false, false),
            ("Early access is open", .promo, .en, .reposting, false, false),
            ("How to repot a root-bound plant in five minutes", .howto, .en, .posted, false, false),
            ("Three signs your plant wants more light", .tip, .en, .edited, false, false),
            ("Calendar reminders vs a plant app: a week-long test", .comparison, .en, .recorded, false, false),
            ("You do not need a green thumb", .myth, .en, .ready, false, false),
            ("Set up reminders for a whole shelf in two minutes", .howto, .en, .ready, false, false),
            ("Por qué la maceta importa más que la tierra", .tip, .es, .ready, false, false),
            ("Your plant list never leaves your device. Here is the proof", .promo, .en, .ready, true, false),
            ("Built-in reminders vs Sprout", .comparison, .en, .idea, false, true),
            ("Turn a photo of your shelf into a care schedule", .ai, .en, .idea, false, false),
            ("The one setting that makes reminders stick", .tip, .en, .idea, true, false),
            ("Care notes without a spreadsheet", .howto, .en, .idea, false, false),
            ("Plant care is not just for people with free time", .myth, .en, .idea, false, false),
            ("Five habits for a happier fern", .tip, .en, .idea, false, false),
            ("Plan your watering week on a Sunday", .howto, .en, .idea, false, false),
            ("Offline care tips, explained in 30 seconds", .ai, .en, .idea, true, false),
            ("What 19 dollars buys you, once", .promo, .en, .idea, false, true),
            ("Water, wait, repeat", .tip, .en, .ready, false, false),
            ("Why your plant tags never get read", .myth, .en, .idea, false, false),
            ("From a wilting leaf to a fix in ten seconds", .howto, .en, .idea, false, false),
            ("Three apps I deleted after switching to Sprout", .comparison, .en, .idea, false, false),
        ]
        let brief = "Open on the problem in one sentence. Show it happening on screen, no cuts. Say the payoff out loud, then show the result landing in the app. End with one line and no hard sell."
        for (n, r) in rows.enumerated() {
            let id = String(format: "SP-%03d", n + 1)
            var i = Idea(id: id, app: "Sprout", category: r.1, language: r.2, hook: r.0, brief: brief, proof: r.1 == .promo ? "Pricing page on screen" : "The reminder arriving on the lock screen",
                         status: r.3, verify: r.4, hold: r.5, createdAt: at(-50), updatedAt: at(-3))
            if [.recorded, .edited, .posted, .reposting].contains(r.3) {
                i.versions = [IdeaVersion(kind: .video, state: .made)]
                i.takes = [Take(n: 1, file: "\(id)_raw_take1.mov", at: at(-30))]
            }
            if r.3 == .reposting { i.versions += [IdeaVersion(kind: .mirrored, state: .made), IdeaVersion(kind: .newHook, state: .planned, hook: "Nobody told me plants could be this easy"), IdeaVersion(kind: .text, state: .planned, text: "I stopped typing my first drafts. Here is what changed.")] }
            if r.3 == .ready { i.queueRank = i.id == "SP-009" ? 0 : nil }
            d.ideas.append(i)
        }
        d.apps = [AppInfo(prefix: "SP", name: "Sprout")]

        // Posts in the last six weeks across channels, with numbers at the marks they have reached.
        let acct = ["instagram-sprout": 140.0, "x-acmestudio": 90.0, "x-sprout": 60.0, "linkedin-founder": 220.0, "youtube-shorts": 300.0, "tiktok": 180.0]
        let channels: [String: Channel] = ["instagram-sprout": .instagram, "x-acmestudio": .x, "x-sprout": .x, "linkedin-founder": .linkedin, "youtube-shorts": .youtube, "tiktok": .tiktok]
        let ideasPosted = ["SP-001", "SP-002", "SP-003", "SP-004", "SP-005"]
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
                                          link: "https://example.com/post/\(n)", postedBy: a == "instagram-sprout" && rnd() < 0.5 ? "Postiz" : "Me", source: .manual, metrics: m))
            }
        }

        // Calendar: the next six weeks, with an X pair kept four hours apart and a repost series.
        let plan = RepostPlanner.plan(idea: d.ideas[0], first: at(2, hour: 10), channel: .instagram, accountID: "instagram-sprout", existing: [], data: d, calendar: calendar)
        d.schedule = plan.map(\.item)
        let sched: [(Double, Int, Channel, String, String, FormatKind)] = [
            (1, 9, .x, "x-acmestudio", "SP-003", .text), (1, 13, .x, "x-sprout", "SP-002", .text), (3, 11, .linkedin, "linkedin-founder", "SP-002", .text),
            (4, 12, .tiktok, "tiktok", "SP-001", .video), (4, 18, .youtube, "youtube-shorts", "SP-001", .video), (6, 10, .instagram, "instagram-sprout", "SP-005", .video),
            (8, 9, .x, "x-acmestudio", "SP-004", .text), (8, 13, .x, "x-sprout", "SP-004", .text), (11, 10, .linkedin, "linkedin-founder", "SP-004", .text), (14, 12, .instagram, "instagram-sprout", "SP-003", .mirrored)]
        for (day, hr, ch, a, id, k) in sched { d.schedule.append(ScheduledItem(date: at(day, hour: hr), channel: ch, accountID: a, ideaID: id, kind: k)) }
        d.schedule.sort { $0.date < $1.date }

        // Comments, outreach, skip list
        let drafts = ["Yes, reminders work offline too.", "It suggests a schedule from the plant type, and you can change it.", ""]
        let texts = ["Does this work offline?", "Does it tell me how much water?", "Price? Is it a subscription?", "Works on Android?", "Love the reminder demo"]
        for (k, t) in texts.enumerated() {
            let p = d.log.filter { $0.channel == .instagram }.dropFirst(k).first
            d.comments.append(EngagementComment(id: "demo-c\(k)", channel: k == 3 ? .x : .instagram, accountID: k == 3 ? "x-acmestudio" : "instagram-sprout", author: ["sam_writes", "plant_pat", "devon.codes", "kai_ops", "mira"][k],
                                                text: t, link: "", postLink: p?.link ?? "", date: at(-Double(k) * 0.4, hour: 8 + k), ideaID: p?.ideaID, draft: k < 2 ? drafts[k] : "", status: k == 4 ? .replied : .new, handledAt: k == 4 ? at(-1) : nil))
        }
        d.outreach = [
            OutreachItem(id: "demo-o1", platform: .reddit, who: "Any good plant reminder apps?", link: "https://reddit.com/r/houseplants/comments/demo1", foundAt: at(-1), problem: "Keeps forgetting to water", mode: .thread, draft: "I use Sprout for that. It reminds me per plant, even offline.", status: .todo, app: "Sprout"),
            OutreachItem(id: "demo-o2", platform: .x, who: "@greenthumb_jo", link: "https://x.com/greenthumb_jo/status/1", foundAt: at(-3), problem: "Kills every fern", mode: .dm, draft: "Saw your post about ferns. Want to try reminders instead?", status: .sent, app: "Sprout"),
            OutreachItem(id: "demo-o3", platform: .reddit, who: "Overwatered my monstera again", link: "https://reddit.com/r/plants/comments/demo3", foundAt: at(-6), problem: "Overwatering", mode: .thread, draft: "A per-plant schedule helps with exactly this.", status: .replied, app: "Sprout"),
            OutreachItem(id: "demo-o4", platform: .x, who: "@rivalapp", link: "https://x.com/rivalapp", foundAt: at(-2), problem: "Competitor account", mode: .dm, status: .todo, app: "Sprout")]
        d.skipList = [SkipEntry(id: "demo-k1", handle: "@rivalapp", note: "Direct competitor. Never contact."), SkipEntry(id: "demo-k2", handle: "@plantbuddy", note: "Competitor")]

        // Funnel, conversions, followers
        for w in 0..<8 {
            let ws = Weeks.start(of: at(-7 * Double(7 - w)), calendar: calendar), g = Double(w)
            d.funnel.append(FunnelWeek(weekStart: ws, app: "Sprout", visits: Int(620 + g * 140 + rnd() * 80), trialsStarted: Int(48 + g * 9), trialsActivated: Int(24 + g * 5), foundingSold: min(50, 2 + w * 4 + (w > 5 ? 1 : 0)), paid: Int(2 + g * 1.4), revenue: Double(Int(2 + g * 1.4) * 19)))
        }
        d.conversions = [Conversion(id: "demo-v1", date: at(-2), app: "Sprout", kind: .founding, amount: 19, logID: "demo-p3"), Conversion(id: "demo-v2", date: at(-4), app: "Sprout", kind: .paid, amount: 19, outreachID: "demo-o3"),
                         Conversion(id: "demo-v3", date: at(-5), app: "Sprout", kind: .trial), Conversion(id: "demo-v4", date: at(-9), app: "Sprout", kind: .founding, amount: 19, logID: "demo-p3")]
        if d.log.count > 3 { d.conversions[0].logID = d.log[3].id; d.conversions[3].logID = d.log[3].id }
        for (a, start, step) in [("instagram-sprout", 18, 6), ("x-acmestudio", 140, 11), ("x-sprout", 60, 7), ("linkedin-founder", 410, 9), ("youtube-shorts", 12, 4), ("tiktok", 25, 8)] {
            for w in 0..<8 { d.followers.append(FollowerPoint(accountID: a, weekStart: Weeks.start(of: at(-7 * Double(7 - w)), calendar: calendar), count: start + w * step + Int(rnd() * 4))) }
        }

        // Product truth
        d.claims = [Claim(id: "demo-a1", app: "Sprout", kind: .approved, text: "Works offline"), Claim(id: "demo-a2", app: "Sprout", kind: .approved, text: "Your plant list stays on your device"),
                    Claim(id: "demo-a3", app: "Sprout", kind: .approved, text: "Care schedules for hundreds of plant types"), Claim(id: "demo-b1", app: "Sprout", kind: .banned, text: "Guarantees a thriving plant", note: "Plants are living things. Never promise results."),
                    Claim(id: "demo-b2", app: "Sprout", kind: .banned, text: "Never dies", note: "Never promise this.")]
        d.prices = [PriceEntry(id: "demo-r1", app: "Sprout", plan: "Early access (demo price)", price: "$19 once", note: "Placeholder"), PriceEntry(id: "demo-r2", app: "Sprout", plan: "Standard (demo price)", price: "$29 once", note: "Placeholder")]
        d.suggestions = [Suggestion(id: "demo-s1", kind: .draftReply, receivedAt: at(0), targetID: "demo-c2", draft: "It is a one-time purchase, no subscription. Early access members get the lowest price.", note: "From the agent")]
        d.lastPostizImport = nil
        return d
    }
}

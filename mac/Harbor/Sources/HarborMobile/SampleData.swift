import Foundation
import HarborSync

/// Example portfolio for trying the app before a Mac is connected, and for previews. Clearly labeled in Settings.
enum SampleData {
    static func make(now: Date = Date()) -> (projects: [ProjectSnapshot], portfolio: PortfolioSnapshot) {
        func weeks(_ base: Double, _ growth: Double) -> [Double] { (0..<12).map { ($0 == 0 ? base : base + growth * Double($0)) } }
        let iso = ISO8601DateFormatter()
        let ago = { (h: Double) in iso.string(from: now.addingTimeInterval(-h * 3600)) }
        let lumen = ProjectSnapshot(
            id: "lumen", name: "Lumen", kind: "ios", stage: "building",
            gist: "Onboarding flow is done. The paywall copy is waiting on your answer, then a TestFlight build.",
            last: "feat: onboarding flow with waitlist · 2d ago", now: "Paywall screen", next: "TestFlight build",
            claudeQuestions: 1, tasks: 3, prs: 0, ci: "ok", dirty: false, staleDays: 0, commits30d: 41, sessions30d: 12, merged30d: 6, attention: 4,
            questions: [QuestionSnapshot(id: "s1|1", text: "Should the paywall show before or after the first scan? Before lifts trial starts but can hurt reviews.", title: "Paywall placement", branch: "main", askedAt: ago(48))],
            conversations: [ConversationSnapshot(id: "c1", title: "Paywall placement", state: "waiting", messageCount: 38, updatedAt: ago(48)),
                            ConversationSnapshot(id: "c2", title: "Onboarding polish", state: "idle", messageCount: 120, updatedAt: ago(100))],
            revenue: RevenueSnapshot(currency: "USD", mrr: 1240, subscribers: 62, newCustomers30d: 14, churned30d: 3, refunds30d: 20,
                                     plans: [PlanShareSnapshot(name: "Pro yearly", mrr: 820), PlanShareSnapshot(name: "Pro monthly", mrr: 420)], weeklyRevenue: weeks(200, 25)),
            traffic: nil, weeklyConvos: [2, 4, 2, 0, 2, 0, 1, 15, 5, 25, 27, 61], weeklyCommits: [1, 9, 1, 0, 2, 0, 2, 10, 3, 30, 44, 18], hasRepo: true, lastActivityAt: ago(2))
        let tempo = ProjectSnapshot(
            id: "tempo", name: "Tempo", kind: "mac", stage: "shipped",
            gist: "Shipped. CI has been failing on main since yesterday.", last: "fix: timer drift after sleep · 1d ago", now: "Fix flaky timer test", next: "Notch widget",
            claudeQuestions: 0, tasks: 0, prs: 2, ci: "fail", dirty: false, staleDays: 1, commits30d: 12, sessions30d: 3, merged30d: 2, attention: 3,
            questions: [], conversations: [ConversationSnapshot(id: "c3", title: "Timer drift", state: "idle", messageCount: 54, updatedAt: ago(30))],
            revenue: nil,
            traffic: TrafficSnapshot(visitors30d: 4200, visitorsPerDay: 140, weeklyVisitorsPerDay: weeks(90, 5), sources: [SourceShareSnapshot(name: "Direct", share: 0.45), SourceShareSnapshot(name: "Google", share: 0.3), SourceShareSnapshot(name: "Product Hunt", share: 0.12)], bounceRate: 0.41, avgVisitSeconds: 96), weeklyConvos: [3, 0, 1, 0, 0, 1, 0, 5, 64, 33, 24, 3], weeklyCommits: [192, 25, 2, 0, 0, 3, 1, 0, 0, 0, 0, 0], hasRepo: true, lastActivityAt: ago(30))
        let atlas = ProjectSnapshot(
            id: "atlas", name: "Atlas web", kind: "web", stage: "maintained",
            gist: "Stable. Some uncommitted work from last week.", last: "chore: update pricing copy · 6d ago", now: "", next: "Pricing page",
            claudeQuestions: 0, tasks: 0, prs: nil, ci: "unknown", dirty: true, staleDays: 6, commits30d: 4, sessions30d: 1, merged30d: 0, attention: 1,
            questions: [], conversations: [], revenue: nil, traffic: nil, weeklyConvos: [0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 3, 2], weeklyCommits: [0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 3, 0], hasRepo: true, lastActivityAt: ago(140))
        let quiet = ProjectSnapshot(
            id: "voice", name: "Voice Control", kind: "other", stage: "paused",
            gist: "Paused until summer.", last: "feat: push to talk · 74d ago", now: "", next: "",
            claudeQuestions: 0, tasks: 0, prs: nil, ci: "none", dirty: false, staleDays: 74, commits30d: 0, sessions30d: 0, merged30d: 0, attention: 0,
            questions: [], conversations: [], revenue: nil, traffic: nil, weeklyConvos: Array(repeating: 0, count: 12), weeklyCommits: Array(repeating: 0, count: 12), hasRepo: true, lastActivityAt: ago(1800))
        let projects = [lumen, tempo, atlas, quiet]
        let portfolio = PortfolioSnapshot(generatedAt: now, scannedAt: now.addingTimeInterval(-240), macName: "Sample Mac", appVersion: "sample",
                                          attentionOrder: ["lumen", "tempo", "atlas"], urgentCount: 2, hidden: [], removed: [],
                                          nodes: [NodeSnapshot(id: "n1", projectId: "lumen", kind: "task", text: "Write paywall copy", status: "open"),
                                                  NodeSnapshot(id: "n2", projectId: "lumen", kind: "task", text: "Renew dev certificate", status: "open"),
                                                  NodeSnapshot(id: "n3", projectId: "lumen", kind: "task", text: "Fix onboarding crash", status: "done")])
        return (projects, portfolio)
    }

    /// A small change log and product doc for the sample "Lumen" app, so the new tabs have something to show before a Mac is connected.
    static func docs(now: Date = Date()) -> [AppDocsSnapshot] {
        let iso = ISO8601DateFormatter()
        func ev(_ id: String, _ hoursAgo: Double, _ type: String, _ text: String, _ details: String? = nil, version: String? = nil, status: String = "Done") -> ChangeEvent {
            ChangeEvent(id: id, when: iso.string(from: now.addingTimeInterval(-hoursAgo * 3600)), actor: "Claude", app: "Lumen", type: type, version: version, status: status, event: text, details: details)
        }
        return [AppDocsSnapshot(projectId: "lumen", changes: [
            ev("s1", 3, "fix", "Fixed crash when the clipboard is empty", "The paste handler assumed a string; it now guards nil."),
            ev("s2", 20, "release", "Shipped 0.4.0 to TestFlight", "Onboarding flow and waitlist.", version: "0.4.0"),
            ev("s3", 30, "design", "New onboarding illustrations"),
            ev("s4", 52, "legal", "Updated privacy policy for analytics", status: "Needs review"),
        ], product: """
        # Lumen: product document

        ## At a glance
        | | |
        |---|---|
        | **What** | A voice-first notes app for iPhone. |
        | **Stage** | Building |

        ## Target customer
        People who think out loud and want clean notes without typing.

        ## Features
        - Dictation with live cleanup
        - Waitlist onboarding
        - Paywall *(planned)*
        """, productAt: iso.string(from: now.addingTimeInterval(-86_400)))]
    }
}

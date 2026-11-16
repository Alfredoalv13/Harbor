import Foundation
import HarborSync
import HarborDesign

extension ProjectSnapshot {
    /// Feeds the shared card logic, the same way the Mac does from its scan.
    var boxInput: HarborProjectInput {
        HarborProjectInput(id: id, name: name, kind: kind, stage: stage, claude: claudeQuestions, tasks: tasks, prs: prs, ci: ci, dirty: dirty, hasRepo: hasRepo ?? true,
                        staleDays: staleDays, commits30d: commits30d, sessions30d: sessions30d, merged30d: merged30d,
                        weeklyCommits: weeklyCommits ?? [], weeklyConvos: weeklyConvos ?? [], last: last, activeHoursAgo: Self.hoursAgo(lastActivityAt),
                        mrr: revenue?.mrr, visitorsPerDay: traffic?.visitorsPerDay, questionPreview: questions.first?.text)
    }
    var card: HarborCardModel { HarborCard.make(boxInput) }
    static func hoursAgo(_ iso: String?) -> Double? {
        guard let iso else { return nil }
        let f = ISO8601DateFormatter()
        let d = f.date(from: iso) ?? { f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.date(from: iso) }()
        return d.map { max(0, Date().timeIntervalSince($0) / 3600) }
    }
}

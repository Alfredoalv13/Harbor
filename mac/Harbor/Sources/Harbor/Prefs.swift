import Foundation

/// User preferences shared by Settings, the notifier and the refresh loop. Views bind to these keys with @AppStorage.
enum Prefs {
    static let scanMinutes = "scanMinutes"
    static let notifyClaude = "notify.claude"
    static let notifyCI = "notify.ci"
    static let notifyPR = "notify.pr"
    static let quietOn = "quiet.on"
    static let quietStart = "quiet.start"
    static let quietEnd = "quiet.end"
    static let syncOn = "sync.on"
    static let syncQuestionText = "sync.questionText"
    static let syncDocs = "sync.docs"
    static let syncMarketing = "sync.marketing"
    static let agentShareEnabled = "agent.share"
    static let agentWriteEnabled = "agent.write"
    static let agentApproveFirst = "agent.approveFirst"
    static let agentExcluded = "agent.excluded"
    static let agentShareFinancials = "agent.financials"

    static func register() {
        UserDefaults.standard.register(defaults: [
            scanMinutes: 15, notifyClaude: true, notifyCI: true, notifyPR: true,
            quietOn: false, quietStart: 22, quietEnd: 7, syncOn: false, syncQuestionText: true, syncDocs: true, syncMarketing: true,
            agentShareEnabled: false, agentWriteEnabled: false, agentApproveFirst: true, agentShareFinancials: false,
        ])
    }

    /// The folder an outside agent reads and writes. Visible in the home folder (not ~/Library) so macOS privacy blocks do not get in the way.
    static var agentRoot: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Harbor Agent", isDirectory: true) }
    static var agentExcludedIDs: [String] { UserDefaults.standard.stringArray(forKey: agentExcluded) ?? [] }

    /// Seconds between background rescans of the project folder.
    static var scanInterval: TimeInterval { TimeInterval(max(5, UserDefaults.standard.integer(forKey: scanMinutes)) * 60) }
}

enum QuietHours {
    /// True when `hour` (0...23) falls inside [start, end), including ranges that cross midnight such as 22 to 7.
    static func contains(hour: Int, start: Int, end: Int) -> Bool {
        if start == end { return false }
        return start < end ? (hour >= start && hour < end) : (hour >= start || hour < end)
    }
}

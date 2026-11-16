import AppKit
import UserNotifications

/// Something new that needs the user, found by comparing two scans.
struct Signal: Equatable, Sendable {
    enum Kind: String, Sendable { case claude, ci, pr }
    let kind: Kind
    let projectID: String
    let title: String
    let body: String
}

enum SignalDiff {
    static func questionKey(_ q: Question) -> String { q.sessionId + "|" + q.ts }

    /// New questions, CI that just started failing and new open pull requests. Projects that were not in `old` are skipped,
    /// so adding a project never produces a burst of alerts.
    static func signals(old: [Project], new: [Project]) -> [Signal] {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [Signal] = []
        for p in new {
            guard let o = before[p.id] else { continue }
            let seen = Set(o.questions.map(questionKey))
            for q in p.questions where !seen.contains(questionKey(q)) {
                out.append(Signal(kind: .claude, projectID: p.id, title: "\(p.name): Claude is waiting", body: String(q.text.prefix(140))))
            }
            if o.ci != "fail", p.ci == "fail" {
                out.append(Signal(kind: .ci, projectID: p.id, title: "\(p.name): CI is failing", body: "The latest run failed."))
            }
            if let a = o.prs, let b = p.prs, b > a {
                out.append(Signal(kind: .pr, projectID: p.id, title: "\(p.name): new pull request", body: b == 1 ? "1 open pull request." : "\(b) open pull requests."))
            }
        }
        return out
    }
}

extension Project {
    /// "1 question · CI failing · 2 PRs", used by the menu bar.
    var summaryLine: String {
        var parts: [String] = []
        if claude > 0 { parts.append(claude == 1 ? "1 question" : "\(claude) questions") }
        if ci == "fail" { parts.append("CI failing") }
        if let n = prs, n > 0 { parts.append(n == 1 ? "1 PR" : "\(n) PRs") }
        if tasks > 0 { parts.append(tasks == 1 ? "1 task" : "\(tasks) tasks") }
        if dirty { parts.append("uncommitted") }
        return parts.joined(separator: " · ")
    }
}

/// Posts local notifications for new signals and opens the right project when one is clicked.
/// Needs a real app bundle: when run with `swift run` there is no bundle and it stays silent.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    weak var model: AppModel?
    private var enabled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    override init() {
        super.init()
        if enabled { UNUserNotificationCenter.current().delegate = self }
    }

    func projectsChanged(old: [Project], new: [Project]) {
        guard enabled, !old.isEmpty else { return } // the first load after launch only sets the baseline
        let d = UserDefaults.standard
        let hour = Calendar.current.component(.hour, from: Date())
        if d.bool(forKey: Prefs.quietOn), QuietHours.contains(hour: hour, start: d.integer(forKey: Prefs.quietStart), end: d.integer(forKey: Prefs.quietEnd)) { return }
        let off = Set(model?.hidden ?? []).union(model?.removed ?? [])
        let signals = SignalDiff.signals(old: old, new: new).filter { s in
            guard !off.contains(s.projectID) else { return false }
            switch s.kind {
            case .claude: return d.bool(forKey: Prefs.notifyClaude)
            case .ci: return d.bool(forKey: Prefs.notifyCI)
            case .pr: return d.bool(forKey: Prefs.notifyPR)
            }
        }
        guard !signals.isEmpty else { return }
        // A long list becomes one summary so a first scan after a long break does not flood the screen.
        let batch: [Signal] = signals.count > 3
            ? [Signal(kind: .claude, projectID: "", title: "\(signals.count) things need you", body: Array(Set(signals.map { $0.title.components(separatedBy: ":")[0] })).sorted().prefix(4).joined(separator: ", "))]
            : signals
        deliver(batch)
    }

    private func deliver(_ batch: [Signal]) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            switch s.authorizationStatus {
            case .notDetermined: center.requestAuthorization(options: [.alert, .sound]) { ok, _ in if ok { Self.post(batch) } }
            case .authorized, .provisional: Self.post(batch)
            default: break
            }
        }
    }

    nonisolated private static func post(_ batch: [Signal]) {
        for s in batch {
            let c = UNMutableNotificationContent()
            c.title = s.title; c.body = s.body; c.sound = .default
            if !s.projectID.isEmpty { c.userInfo = ["projectID": s.projectID]; c.threadIdentifier = s.projectID }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }

    // ---- Settings support ----
    func authorizationStatus() async -> UNAuthorizationStatus? {
        guard enabled else { return nil }
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
    func requestAccess() async {
        guard enabled else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.content.userInfo["projectID"] as? String
        await MainActor.run {
            WindowHider.showMain()
            if let id { self.model?.selectedID = id; self.model?.openProject(id) }
        }
    }
}

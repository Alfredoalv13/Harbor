import Foundation

/// "12 minutes ago", "3 hours ago", "5 days ago", like the web dashboard. Empty when the time is unknown.
func ago(_ iso: String?) -> String {
    guard let iso else { return "" }
    let f = ISO8601DateFormatter()
    guard let d = f.date(from: iso) ?? { f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f.date(from: iso) }() else { return "" }
    let m = max(0, Int(Date().timeIntervalSince(d) / 60))
    if m < 2 { return "just now" }
    if m < 60 { return "\(m) minutes ago" }
    let h = Int((Double(m) / 60).rounded())
    if h < 24 { return "\(h) hour\(h == 1 ? "" : "s") ago" }
    let days = Int((Double(h) / 24).rounded())
    return days == 1 ? "yesterday" : "\(days) days ago"
}
func currency(_ code: String?) -> String { (code == nil || code == "USD") ? "$" : (code ?? "") + " " }
func whole(_ v: Double) -> String { Int(v.rounded()).formatted() }

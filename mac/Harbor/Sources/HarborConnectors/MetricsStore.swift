import Foundation

/// Latest snapshot per project plus an append-only daily history, in ~/Library/Application Support/Harbor/.
/// History keeps one line per project per day (date, MRR, visitors per day), which powers the growth time-lapse later.
public final class MetricsStore {
    public let dir: URL
    public init(dir: URL? = nil) {
        self.dir = dir ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Harbor", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.dir, withIntermediateDirectories: true)
    }
    var latestURL: URL { dir.appendingPathComponent("metrics.json") }
    var historyURL: URL { dir.appendingPathComponent("history.jsonl") }
    private var enc: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e }
    private var dec: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    public func loadLatest() -> [String: ProjectMetrics] {
        guard let d = try? Data(contentsOf: latestURL), let m = try? dec.decode([String: ProjectMetrics].self, from: d) else { return [:] }
        return m
    }
    public func saveLatest(_ m: [String: ProjectMetrics]) { if let d = try? enc.encode(m) { try? d.write(to: latestURL, options: .atomic) } }

    public struct Point: Codable, Equatable { public var date: String; public var projectId: String; public var mrr: Double?; public var visitorsPerDay: Double? }
    /// Appends today's point for each project unless that project already has one for the same day.
    public func appendHistory(_ list: [ProjectMetrics], now: Date) {
        let day = ISO8601DateFormatter.string(from: now, timeZone: .current, formatOptions: [.withFullDate])
        let have = Set(history().filter { $0.date == day }.map(\.projectId))
        var lines = Data()
        for m in list where !have.contains(m.projectId) && (m.revenue != nil || m.traffic != nil) {
            if let d = try? enc.encode(Point(date: day, projectId: m.projectId, mrr: m.revenue?.mrr, visitorsPerDay: m.traffic?.visitorsPerDay)) { lines.append(d); lines.append(0x0A) }
        }
        guard !lines.isEmpty else { return }
        if let h = try? FileHandle(forWritingTo: historyURL) { h.seekToEndOfFile(); h.write(lines); try? h.close() } else { try? lines.write(to: historyURL, options: .atomic) }
    }
    public func history() -> [Point] {
        guard let s = try? String(contentsOf: historyURL, encoding: .utf8) else { return [] }
        return s.split(separator: "\n").compactMap { try? dec.decode(Point.self, from: Data($0.utf8)) }
    }
}

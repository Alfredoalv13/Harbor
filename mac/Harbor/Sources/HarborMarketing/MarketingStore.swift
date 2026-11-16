import Foundation

/// Persists `MarketingData` as one JSON file. Writes are atomic. A file that cannot be read is moved aside, never overwritten.
public final class MarketingStore: @unchecked Sendable {
    private let url: URL
    private let lock = NSLock()
    private var data: MarketingData
    public private(set) var loadNote: String?
    /// Called after every change, outside the lock.
    public var onChange: (@Sendable () -> Void)?

    public init(url: URL) {
        self.url = url
        let fm = FileManager.default
        if let d = try? Data(contentsOf: url) {
            do { data = try MarketingCoding.decoder.decode(MarketingData.self, from: d) }
            catch {
                let aside = url.deletingLastPathComponent().appendingPathComponent("marketing.unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? fm.moveItem(at: url, to: aside)
                loadNote = "marketing.json could not be read, so it was moved to \(aside.lastPathComponent) and a new file was started."
                data = MarketingData()
            }
        } else { data = MarketingData() }
    }

    public var snapshot: MarketingData { lock.lock(); defer { lock.unlock() }; return data }

    @discardableResult
    public func update<T>(_ f: (inout MarketingData) -> T) -> T {
        lock.lock()
        let r = f(&data)
        saveLocked()
        lock.unlock()
        onChange?()
        return r
    }

    private func saveLocked() {
        guard let d = try? MarketingCoding.encoder.encode(data) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".tmp-" + UUID().uuidString)
        do {
            try d.write(to: tmp)
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: url) }
        } catch { try? fm.removeItem(at: tmp) }
    }
}

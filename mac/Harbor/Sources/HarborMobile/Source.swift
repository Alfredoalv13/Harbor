import Foundation
import CloudKit
import HarborSync

public enum AccountState: Equatable, Sendable { case available, noAccount, restricted, unknown }

/// A batch of changes since the last sync token.
public struct SnapshotChanges: Sendable {
    public var projects: [ProjectSnapshot] = []
    public var deleted: [String] = []        // project ids
    public var portfolio: PortfolioSnapshot?
    public var docs: [AppDocsSnapshot] = []   // change log, product doc and pitch per project
    public var deletedDocs: [String] = []     // project ids
    public var marketing: Data?               // the Marketing hub's copy; the phone decodes it
    public var token: Data?
    public var reset = false                 // the server forgot our token: replace everything
    public init(projects: [ProjectSnapshot] = [], deleted: [String] = [], portfolio: PortfolioSnapshot? = nil, docs: [AppDocsSnapshot] = [], deletedDocs: [String] = [], marketing: Data? = nil, token: Data? = nil, reset: Bool = false) {
        self.projects = projects; self.deleted = deleted; self.portfolio = portfolio; self.docs = docs; self.deletedDocs = deletedDocs; self.marketing = marketing; self.token = token; self.reset = reset }
}

public protocol PhoneSnapshotSource: Sendable {
    func account() async -> AccountState
    func changes(since token: Data?) async throws -> SnapshotChanges
    /// Sends the phone's unconfirmed task and note edits to the Mac, through this device's own record.
    func push(_ batch: EditBatch) async throws
}
public extension PhoneSnapshotSource { func push(_ batch: EditBatch) async throws {} }

/// Reads what the Mac published (see docs/SYNC.md), incrementally, with a CloudKit change token.
public struct CloudKitSnapshotSource: PhoneSnapshotSource {
    public init() {}
    private var container: CKContainer { CKContainer(identifier: SyncConfig.containerID) }

    public func account() async -> AccountState {
        switch try? await container.accountStatus() {
        case .available: return .available
        case .noAccount: return .noAccount
        case .restricted: return .restricted
        default: return .unknown
        }
    }

    public func push(_ batch: EditBatch) async throws { try await CloudKitStore().saveEdits(batch) }

    public func changes(since tokenData: Data?) async throws -> SnapshotChanges {
        let db = container.privateCloudDatabase
        let zone = CKRecordZone.ID(zoneName: SyncConfig.zoneName, ownerName: CKCurrentUserDefaultName)
        var token = tokenData.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        var out = SnapshotChanges()
        var more = true
        while more {
            do {
                let r = try await db.recordZoneChanges(inZoneWith: zone, since: token)
                for (_, result) in r.modificationResultsByID {
                    // Besides the Mac's `portfolio` snapshot, the Portfolio type also holds this phone's `edits.<device>` records and the Mac's `docs.<project>` records.
                    guard case .success(let m) = result, !m.record.recordID.recordName.hasPrefix(EditBatch.prefix), let payload = m.record.encryptedValues["payload"] as? Data else { continue }
                    let name = m.record.recordID.recordName
                    switch m.record.recordType {
                    case SnapshotRecord.Kind.project.rawValue:
                        if let p = try? SnapshotCoding.decoder.decode(ProjectSnapshot.self, from: payload) { out.projects.removeAll { $0.id == p.id }; out.projects.append(p) }
                    case SnapshotRecord.Kind.portfolio.rawValue:
                        if name == SnapshotRecord.marketingName { out.marketing = payload }
                        else if name.hasPrefix(SnapshotRecord.docsPrefix) {
                            if let d = try? SnapshotCoding.decoder.decode(AppDocsSnapshot.self, from: payload) { out.docs.removeAll { $0.projectId == d.projectId }; out.docs.append(d) }
                        } else if let pf = try? SnapshotCoding.decoder.decode(PortfolioSnapshot.self, from: payload) { out.portfolio = pf }
                    default: break
                    }
                }
                for d in r.deletions where d.recordType == SnapshotRecord.Kind.project.rawValue {
                    out.deleted.append(String(d.recordID.recordName.dropFirst("project.".count)))
                }
                for d in r.deletions where d.recordType == SnapshotRecord.Kind.portfolio.rawValue && d.recordID.recordName.hasPrefix(SnapshotRecord.docsPrefix) {
                    out.deletedDocs.append(String(d.recordID.recordName.dropFirst(SnapshotRecord.docsPrefix.count)))
                }
                token = r.changeToken; more = r.moreComing
                out.token = try? NSKeyedArchiver.archivedData(withRootObject: r.changeToken, requiringSecureCoding: true)
            } catch let e as CKError where e.code == .zoneNotFound {
                return out   // the Mac has not published yet
            } catch let e as CKError where e.code == .changeTokenExpired {
                token = nil; out = SnapshotChanges(reset: true)
            }
        }
        return out
    }
}

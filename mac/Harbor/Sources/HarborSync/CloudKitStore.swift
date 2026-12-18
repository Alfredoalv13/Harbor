import Foundation
import CloudKit
#if os(macOS)
import Security
#endif

public enum SyncConfig {
    public static let containerID = "iCloud.dev.example.harbor"
    public static let zoneName = "Harbor"
}

/// Stores snapshot records in the user's private CloudKit database, in one custom zone.
/// The payload goes into an encrypted field, so Apple's servers hold ciphertext only.
public struct CloudKitStore: SnapshotStore {
    private let db: CKDatabase
    private let zone = CKRecordZone(zoneName: SyncConfig.zoneName)

    public init() { db = CKContainer(identifier: SyncConfig.containerID).privateCloudDatabase }

    /// CloudKit raises an exception, not an error, when the app lacks the iCloud entitlement, so look before touching it.
    public static var isAvailable: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let v = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil) as? [String] else { return false }
        return v.contains("CloudKit")
        #else
        return true
        #endif
    }

    public func prepare() async throws { _ = try await db.save(zone) }

    private func id(_ kind: SnapshotRecord.Kind, _ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zone.zoneID) }

    public func save(_ records: [SnapshotRecord]) async throws {
        for batch in stride(from: 0, to: records.count, by: 200).map({ Array(records[$0..<min($0 + 200, records.count)]) }) {
            let cks = batch.map { r -> CKRecord in
                let c = CKRecord(recordType: r.kind.rawValue, recordID: id(r.kind, r.name))
                c["schema"] = r.schema as CKRecordValue
                c["hash"] = r.hash as CKRecordValue
                c["updatedAt"] = r.updatedAt as CKRecordValue
                c.encryptedValues["payload"] = r.payload
                return c
            }
            let result = try await db.modifyRecords(saving: cks, deleting: [], savePolicy: .allKeys)
            for (_, r) in result.saveResults { if case .failure(let e) = r { throw e } }
        }
    }

    public func delete(_ records: [(kind: SnapshotRecord.Kind, name: String)]) async throws {
        let ids = records.map { id($0.kind, $0.name) }
        let result = try await db.modifyRecords(saving: [], deleting: ids)
        for (_, r) in result.deleteResults { if case .failure(let e) = r, (e as? CKError)?.code != .unknownItem { throw e } }
    }

    // ---- companion edits ----

    /// The companion writes one record of its own, so the Mac never has two writers on a record. Same record type as the portfolio, so no new schema is needed.
    public func saveEdits(_ batch: EditBatch) async throws {
        try await prepare()
        let data = try SnapshotCoding.encoder.encode(batch)
        try await save([SnapshotRecord(kind: .portfolio, name: EditBatch.recordName(batch.device), schema: SnapshotSchema.version,
                                       hash: SnapshotPublisher.hash(data), updatedAt: Date(), payload: data)])
    }

    /// Edit batches written since `token` (nil = all). Returns the new token to remember.
    public func fetchEdits(since tokenData: Data?) async throws -> (batches: [EditBatch], token: Data?) {
        var token = tokenData.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        var out: [EditBatch] = []
        var newToken = tokenData
        var more = true
        while more {
            do {
                let r = try await db.recordZoneChanges(inZoneWith: zone.zoneID, since: token)
                for (_, result) in r.modificationResultsByID {
                    guard case .success(let m) = result, m.record.recordID.recordName.hasPrefix(EditBatch.prefix),
                          let payload = m.record.encryptedValues["payload"] as? Data,
                          let b = try? SnapshotCoding.decoder.decode(EditBatch.self, from: payload) else { continue }
                    out.append(b)
                }
                token = r.changeToken; more = r.moreComing
                newToken = try? NSKeyedArchiver.archivedData(withRootObject: r.changeToken, requiringSecureCoding: true)
            } catch let e as CKError where e.code == .zoneNotFound {
                return (out, newToken)
            } catch let e as CKError where e.code == .changeTokenExpired {
                token = nil; out = []; newToken = nil
            }
        }
        return (out, newToken)
    }
}

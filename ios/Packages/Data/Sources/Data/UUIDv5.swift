import CryptoKit
import Domain
import Foundation

/// Name-based UUIDs (RFC 9562 §5.5), the same as Postgres `uuid_generate_v5(namespace, name)`.
enum UUIDv5 {
    static func make(namespace: UUID, name: String) -> UUID {
        var hasher = Insecure.SHA1()
        withUnsafeBytes(of: namespace.uuid) { hasher.update(bufferPointer: $0) }
        hasher.update(data: Data(name.utf8))
        var bytes = Array(hasher.finalize().prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50 // version 5
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC variant
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// A rule version's ID: UUIDv5(taskId, effectiveFrom), so two devices editing on the same day write the
    /// same row (§2.7, C5). The name is the date as stored, `YYYY-MM-DD`.
    static func ruleVersionID(task: TaskID, effectiveFrom: LogicalDate) throws -> RuleVersionID {
        guard let namespace = UUID(uuidString: task.rawValue) else { throw DecodingFailure("Task ID isn't a UUID: \(task)") }
        return RuleVersionID(rawValue: make(namespace: namespace, name: Stored.date(effectiveFrom)).uuidString.lowercased())
    }
}

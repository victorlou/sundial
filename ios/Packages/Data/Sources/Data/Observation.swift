import Domain
import PowerSync

extension PowerSyncDatabaseProtocol {
    /// Reads once now and again whenever any of `tables` changes (architecture §4.1). Each read runs in one read
    /// transaction, so values built from several queries come from one consistent snapshot.
    func observe<Value: Sendable>(
        tables: [String], read: @escaping @Sendable (any Transaction) throws -> Value
    ) -> AsyncThrowingStream<Value, Error> {
        // PowerSync works out which tables a watch depends on from the query plan, so one cheap query that
        // touches every table is enough to be told about changes to any of them.
        let trigger = "SELECT " + tables.map { "(SELECT 1 FROM \($0) LIMIT 1)" }.joined(separator: ", ")
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await _ in try watch(sql: trigger, parameters: [], mapper: { _ in 0 }) {
                        continuation.yield(try await readTransaction(callback: read))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

extension ConnectionContext {
    /// Throws `RepositoryError.notFound` unless a live (not soft-deleted) row has this ID. Writes go through
    /// PowerSync's views, whose triggers SQLite doesn't count as changes, so an UPDATE can't report a miss itself.
    func requireRow(_ table: String, _ id: String) throws {
        let found = try getOptional(sql: "SELECT 1 FROM \(table) WHERE id = ? AND deleted_at IS NULL", parameters: [id]) { _ in true }
        if found == nil { throw RepositoryError.notFound }
    }
}

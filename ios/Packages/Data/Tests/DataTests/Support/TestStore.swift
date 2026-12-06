@testable import Data
import Domain
import Foundation
import PowerSync
import Testing

/// A temporary on-disk database with the repositories over it. Each test gets its own directory.
struct TestStore {
    let directory: URL
    let db: any PowerSyncDatabaseProtocol
    let clock: DeviceClock

    var home: LocalHomeRepository { LocalHomeRepository(db: db, clock: clock) }
    var tasks: LocalTaskRepository { LocalTaskRepository(db: db, clock: clock) }
    var dayBoundary: DayBoundary { DayBoundary(db: db, clock: clock) }

    /// Runs `body` with a fresh store, then closes it and deletes its directory.
    static func with<T>(clock: DeviceClock = .fixed(), _ body: (TestStore) async throws -> T) async throws -> T {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sundial-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = TestStore(directory: directory, db: SundialDatabase.open(.file(directory), backendEnvironment: "Test"), clock: clock)
        // A test that reopened the store has closed this database already.
        do {
            let result = try await body(store)
            try? await store.db.close()
            return result
        } catch {
            try? await store.db.close()
            throw error
        }
    }

    /// Closes the database and opens the same file again, as a relaunch does.
    func reopened() async throws -> TestStore {
        try await db.close()
        return TestStore(directory: directory, db: SundialDatabase.open(.file(directory), backendEnvironment: "Test"), clock: clock)
    }

    /// The upload queue's operations, in order: (table, op).
    func queuedOperations() async throws -> [(table: String, op: String, data: [String: String?])] {
        // Reading a batch doesn't remove it from the queue.
        let batch = try await db.getCrudBatch(limit: 1_000_000)
        return (batch?.crud ?? []).map { ($0.table, $0.op.rawValue, $0.opData ?? [:]) }
    }

    func count(_ table: String, where condition: String = "1") async throws -> Int {
        try await db.get(sql: "SELECT count(*) FROM \(table) WHERE \(condition)", parameters: []) { try $0.getInt(index: 0) }
    }
}

extension DeviceClock {
    /// A clock stopped at `date`, in `timeZone`.
    static func fixed(_ date: Date = Date(timeIntervalSince1970: 1_790_000_000), timeZone: TimeZone = TimeZone(identifier: "Europe/London")!) -> DeviceClock {
        DeviceClock(now: { date }, timeZone: { timeZone })
    }

    /// A clock that can be moved, for DayBoundary tests.
    static func movable(_ state: MovableClock) -> DeviceClock {
        DeviceClock(now: { state.now }, timeZone: { state.timeZone }, changes: state.changes, sleep: state.sleep)
    }
}

/// A clock the test moves by hand. Sleepers wake when it's moved past their instant; `announce` stands in for
/// the system's time zone and clock change notifications.
final class MovableClock: @unchecked Sendable {
    private struct Sleeper {
        let id: UUID
        let until: Date
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var _now: Date
    private var _timeZone: TimeZone
    private var sleepers: [Sleeper] = []
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]

    init(_ now: Date, _ timeZone: TimeZone) {
        _now = now
        _timeZone = timeZone
    }

    var now: Date { lock.withLock { _now } }
    var timeZone: TimeZone { lock.withLock { _timeZone } }

    func set(_ now: Date, _ timeZone: TimeZone, announce: Bool = false) {
        let (woken, told) = lock.withLock {
            _now = now
            _timeZone = timeZone
            let woken = sleepers.filter { $0.until <= now }
            sleepers.removeAll { $0.until <= now }
            return (woken, announce ? Array(listeners.values) : [])
        }
        woken.forEach { $0.continuation.resume() }
        told.forEach { $0.yield() }
    }

    @Sendable func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        lock.withLock { listeners[id] = continuation }
        continuation.onTermination = { [weak self] _ in self?.lock.withLock { _ = self?.listeners.removeValue(forKey: id) } }
        return stream
    }

    @Sendable func sleep(until instant: Date) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let ready = lock.withLock {
                    guard _now < instant else { return true }
                    sleepers.append(Sleeper(id: id, until: instant, continuation: continuation))
                    return false
                }
                if ready { continuation.resume() }
            }
        } onCancel: {
            let cancelled = lock.withLock {
                let found = sleepers.first { $0.id == id }
                sleepers.removeAll { $0.id == id }
                return found
            }
            cancelled?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Waits until something sleeps until `instant` and something listens for changes, so a move isn't missed.
    func waitForSleeper(until instant: Date) async throws {
        for _ in 0..<500 {
            let ready = lock.withLock { sleepers.contains { $0.until == instant } && !listeners.isEmpty }
            if ready { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Nothing slept until \(instant)")
    }

    /// The instant at a wall-clock time in a zone.
    static func instant(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

/// The worked examples' week (domain model): Mon 2026-09-28 to Sun 2026-10-04.
enum Week {
    static let mon = LogicalDate(year: 2026, month: 9, day: 28)
    static let tue = mon + 1
    static let wed = mon + 2
    static let thu = mon + 3
    static let fri = mon + 4
    static let sat = mon + 5
}

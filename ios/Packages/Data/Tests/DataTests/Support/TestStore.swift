@testable import Data
import Domain
import Foundation
import PowerSync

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
        DeviceClock(now: { state.now }, timeZone: { state.timeZone })
    }
}

final class MovableClock: @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date
    private var _timeZone: TimeZone

    init(_ now: Date, _ timeZone: TimeZone) {
        _now = now
        _timeZone = timeZone
    }

    var now: Date { lock.withLock { _now } }
    var timeZone: TimeZone { lock.withLock { _timeZone } }

    func set(_ now: Date, _ timeZone: TimeZone) {
        lock.withLock {
            _now = now
            _timeZone = timeZone
        }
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

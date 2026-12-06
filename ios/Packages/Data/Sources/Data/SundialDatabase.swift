import Foundation
import PowerSync

/// Opens the local database (architecture §3, 06 §1). The app owns its lifetime.
public enum SundialDatabase {
    public enum Location: Sendable {
        /// The app's own container (Application Support). Not the App Group until widgets (architecture §3).
        case appContainer
        /// A file at an absolute path. Tests use a temporary directory.
        case file(URL)
    }

    /// The file name includes the backend environment, so Local and Dev builds on one simulator never share
    /// a database or an upload queue (06 §1).
    public static func fileName(backendEnvironment: String) -> String {
        "sundial-\(backendEnvironment).sqlite"
    }

    /// Opens the database without connecting: P1 is local-only, and every write is queued until P2's first
    /// `connect()` (ADR-014).
    public static func open(_ location: Location, backendEnvironment: String) -> any PowerSyncDatabaseProtocol {
        let name = fileName(backendEnvironment: backendEnvironment)
        let path = switch location {
        case .appContainer: name
        case .file(let directory): directory.appendingPathComponent(name).path
        }
        return PowerSyncDatabase(schema: SundialSchema.schema, dbFilename: path, logger: DefaultLogger(minSeverity: .warning))
    }
}

/// The local database and the repositories over it. The App target owns its lifetime (architecture §3).
public final class LocalStore: Sendable {
    let db: any PowerSyncDatabaseProtocol
    public let home: LocalHomeRepository
    public let tasks: LocalTaskRepository
    public let dayBoundary: DayBoundary

    public init(_ location: SundialDatabase.Location, backendEnvironment: String, clock: DeviceClock = .system) {
        db = SundialDatabase.open(location, backendEnvironment: backendEnvironment)
        home = LocalHomeRepository(db: db, clock: clock)
        tasks = LocalTaskRepository(db: db, clock: clock)
        dayBoundary = DayBoundary(db: db, clock: clock)
    }

    public func close() async throws {
        try await db.close()
    }
}

/// The device's clock and time zone. Only `DayBoundary` derives dates from them (architecture §6);
/// repositories use them for audit timestamps (`created_at`, `occurred_at`, `tz_id`).
public struct DeviceClock: Sendable {
    public var now: @Sendable () -> Date
    public var timeZone: @Sendable () -> TimeZone
    /// Signals each time the user or the network changes the time zone or the clock.
    public var changes: @Sendable () -> AsyncStream<Void>
    /// Returns once the clock has reached the instant. Throws if the task is cancelled first.
    public var sleep: @Sendable (_ until: Date) async throws -> Void

    public init(
        now: @escaping @Sendable () -> Date,
        timeZone: @escaping @Sendable () -> TimeZone,
        changes: @escaping @Sendable () -> AsyncStream<Void> = DeviceClock.systemChanges,
        sleep: @escaping @Sendable (_ until: Date) async throws -> Void = DeviceClock.continuousSleep
    ) {
        self.now = now
        self.timeZone = timeZone
        self.changes = changes
        self.sleep = sleep
    }

    public static let system = DeviceClock(now: { Date() }, timeZone: { TimeZone.current })

    /// `NSSystemTimeZoneDidChange` and `NSSystemClockDidChange`.
    @Sendable public static func systemChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let center = NotificationCenter.default
            let observers = Observers(
                [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange].map { name in
                    center.addObserver(forName: name, object: nil, queue: nil) { _ in
                        // The cached zone stays stale until reset.
                        NSTimeZone.resetSystemTimeZone()
                        continuation.yield()
                    }
                }
            )
            continuation.onTermination = { _ in observers.tokens.forEach(center.removeObserver) }
        }
    }

    /// Sleeps on the continuous clock, which keeps counting while the app is suspended, so a wake after the
    /// instant returns straight away.
    @Sendable public static func continuousSleep(until instant: Date) async throws {
        let seconds = max(0, instant.timeIntervalSinceNow)
        try await Task.sleep(for: .seconds(seconds), tolerance: .seconds(1), clock: .continuous)
    }

    private final class Observers: @unchecked Sendable {
        let tokens: [any NSObjectProtocol]
        init(_ tokens: [any NSObjectProtocol]) { self.tokens = tokens }
    }
}

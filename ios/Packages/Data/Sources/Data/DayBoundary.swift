import Domain
import Foundation
import PowerSync

/// `LogicalDateProvider` (architecture §3): the only code that reads the clock and the time zone to derive a date.
/// It passes the wall clock, the profile's day start, and the stored latest date to `DayBoundaryRule` (§4), and
/// stores the result, so the date never goes backwards on this device, even across relaunches (DM-20).
public struct DayBoundary: LogicalDateProvider {
    let db: any PowerSyncDatabaseProtocol
    let clock: DeviceClock

    public init(db: any PowerSyncDatabaseProtocol, clock: DeviceClock = .system) {
        self.db = db
        self.clock = clock
    }

    public func logicalDate(for profile: Profile) async throws -> LogicalDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = clock.timeZone()
        let wall = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: clock.now())
        guard let year = wall.year, let month = wall.month, let day = wall.day, let hour = wall.hour, let minute = wall.minute,
              let wallDate = LogicalDate(validatingYear: year, month: month, day: day)
        else { throw DecodingFailure("The wall clock has no Gregorian date") }

        return try await db.writeTransaction { tx in
            let stored = try tx.getOptional(
                sql: "SELECT latest_date FROM device_logical_dates WHERE id = ?", parameters: [profile.id.rawValue]
            ) { c in c.getStringOptional(index: 0) }
            let latest = try Stored.date(stored ?? nil)
            let date = DayBoundaryRule.logicalDate(
                wallDate: wallDate, minutesSinceMidnight: hour * 60 + minute, dayStartMinutes: profile.dayStartMinutes, latestUsed: latest
            )
            if stored == nil {
                try tx.execute(
                    sql: "INSERT INTO device_logical_dates (id, latest_date) VALUES (?, ?)", parameters: [profile.id.rawValue, Stored.date(date)]
                )
            } else if date != latest {
                try tx.execute(
                    sql: "UPDATE device_logical_dates SET latest_date = ? WHERE id = ?", parameters: [Stored.date(date), profile.id.rawValue]
                )
            }
            return date
        }
    }

    /// Emits the date now, then each time it changes: when the day start passes, the time zone or the clock
    /// changes, or the profile's day start is edited (architecture §4.1). Emits nothing while the profile is missing.
    public func observeLogicalDate(for id: ProfileID) -> AsyncThrowingStream<LogicalDate, Error> {
        let (triggers, input) = AsyncStream<Trigger>.makeStream()
        return AsyncThrowingStream { continuation in
            let profiles = Task {
                do {
                    let stream = db.observe(tables: ["profiles"]) { tx in
                        try tx.getOptional(
                            sql: "SELECT \(Rows.profileColumns) FROM profiles WHERE id = ? AND deleted_at IS NULL",
                            parameters: [id.rawValue],
                            mapper: Rows.profile
                        ).flatMap { [$0].readable().first }
                    }
                    for try await profile in stream { input.yield(.profile(profile)) }
                } catch {
                    input.yield(.failure(error))
                }
            }
            let changes = Task {
                for await _ in clock.changes() { input.yield(.tick) }
            }
            let main = Task {
                var profile: Profile?
                var last: LogicalDate?
                var timer: Task<Void, Never>?
                defer { timer?.cancel() }
                for await trigger in triggers {
                    switch trigger {
                    case .profile(let changed): profile = changed
                    case .tick: break
                    case .failure(let error):
                        continuation.finish(throwing: error)
                        return
                    }
                    guard let profile else { continue }
                    do {
                        let date = try await logicalDate(for: profile)
                        if date != last {
                            last = date
                            continuation.yield(date)
                        }
                    } catch {
                        continuation.finish(throwing: error)
                        return
                    }
                    timer?.cancel()
                    let boundary = Self.nextBoundary(after: clock.now(), dayStart: profile.dayStartMinutes, timeZone: clock.timeZone())
                    timer = Task { [clock] in
                        guard (try? await clock.sleep(boundary)) != nil else { return }
                        input.yield(.tick)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                profiles.cancel()
                changes.cancel()
                main.cancel()
                input.finish()
            }
        }
    }

    enum Trigger: Sendable {
        case profile(Profile?)
        case tick
        case failure(any Error)
    }

    /// The first instant after `date` when the wall clock in `timeZone` reaches the day start. If a DST change
    /// skips that time, the first instant after the gap; if it repeats it, the first of the two (domain model §4).
    static func nextBoundary(after date: Date, dayStart: Int, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let time = DateComponents(hour: dayStart / 60, minute: dayStart % 60, second: 0)
        return calendar.nextDate(after: date, matching: time, matchingPolicy: .nextTime, repeatedTimePolicy: .first)
            ?? date.addingTimeInterval(3600)
    }
}


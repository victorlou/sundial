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
}

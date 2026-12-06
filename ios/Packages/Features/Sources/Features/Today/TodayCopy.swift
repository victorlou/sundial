import Domain
import Foundation

/// Today's words (design §3, §4), as pure functions so tests can check every state. All of them come from the
/// string catalog (NFR-08), with plural variants for counts.
enum TodayCopy {
    /// The trailing tag: "2 days late", "Skipped", or nil for none.
    static func tag(for item: TodayItem, locale: Locale = .current) -> String? {
        switch item.resolution {
        case .done: return nil
        case .skipped: return String(localized: "Skipped", bundle: .module, locale: locale)
        case .open:
            guard item.warning != .none else { return nil }
            return String(localized: "\(item.daysOverdue) days late", bundle: .module, locale: locale)
        }
    }

    /// The snoozed footer's tag: "Back Sat" within a week, else "Back Oct 12".
    static func back(_ until: LogicalDate, today: LogicalDate, locale: Locale = .current) -> String {
        String(localized: "Back \(shortDay(until, today: today, locale: locale))", bundle: .module, locale: locale)
    }

    /// VoiceOver's label for a row, exactly as in design §3's table.
    static func accessibilityLabel(for item: TodayItem, today: LogicalDate, locale: Locale = .current) -> String {
        let title = item.task.title
        if let until = item.snoozedUntil {
            let day = longDay(until, today: today, locale: locale)
            return String(localized: "\(title), snoozed, back \(day)", bundle: .module, locale: locale)
        }
        switch item.resolution {
        case .done:
            return String(localized: "\(title), done", bundle: .module, locale: locale)
        case .skipped:
            return String(localized: "\(title), skipped", bundle: .module, locale: locale)
        case .open:
            let days = item.daysOverdue
            return switch item.warning {
            case .none: String(localized: "\(title), not done", bundle: .module, locale: locale)
            case .mild: String(localized: "\(title), \(days) days late, mild", bundle: .module, locale: locale)
            case .strong: String(localized: "\(title), \(days) days late, strong", bundle: .module, locale: locale)
            case .severe: String(localized: "\(title), \(days) days late, severe", bundle: .module, locale: locale)
            }
        }
    }

    /// A slot header's count: "2 left", or "Done".
    static func left(_ open: Int, locale: Locale = .current) -> String {
        open == 0
            ? String(localized: "Done", bundle: .module, locale: locale)
            : String(localized: "\(open) left", bundle: .module, locale: locale)
    }

    /// The sun's path for VoiceOver, and the count a tap shows: "4 of 9 done".
    static func progress(_ resolved: Int, of total: Int, locale: Locale = .current) -> String {
        String(localized: "\(resolved) of \(total) done", bundle: .module, locale: locale)
    }

    /// The date with the count a tap on the sun's path shows: "September 28 · 4 of 9".
    static func dateWithCount(_ date: LogicalDate, _ resolved: Int, of total: Int, locale: Locale = .current) -> String {
        let day = monthDay(date, locale: locale)
        return String(localized: "\(day) · \(resolved) of \(total)", bundle: .module, locale: locale)
    }

    /// The header's weekday, "Monday", and date, "September 28".
    static func weekday(_ date: LogicalDate, locale: Locale = .current) -> String {
        format(date, Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.wide))
    }

    static func monthDay(_ date: LogicalDate, locale: Locale = .current) -> String {
        format(date, Date.FormatStyle(locale: locale, timeZone: .gmt).month(.wide).day())
    }

    // MARK: Dates

    /// The weekday within six days, so it can't be mistaken for one in another week; otherwise the month and day.
    static func shortDay(_ date: LogicalDate, today: LogicalDate, locale: Locale) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: .gmt)
        return isThisWeek(date, today) ? format(date, style.weekday(.abbreviated)) : format(date, style.month(.abbreviated).day())
    }

    static func longDay(_ date: LogicalDate, today: LogicalDate, locale: Locale) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: .gmt)
        return isThisWeek(date, today) ? format(date, style.weekday(.wide)) : format(date, style.month(.wide).day())
    }

    static func isThisWeek(_ date: LogicalDate, _ today: LogicalDate) -> Bool {
        (0...6).contains(date - today)
    }

    /// Formats a logical date as midnight UTC, so no time zone can move it to another day.
    static func format(_ date: LogicalDate, _ style: Date.FormatStyle) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let instant = calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day)) ?? Date(timeIntervalSince1970: 0)
        var style = style
        style.calendar = calendar
        return instant.formatted(style)
    }
}

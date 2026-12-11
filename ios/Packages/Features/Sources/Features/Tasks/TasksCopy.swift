import Domain
import Foundation

/// The words of the Tasks list and a task's detail (design §6), as pure functions so tests can check them. All of
/// them come from the string catalog (NFR-08).
enum TasksCopy {
    // MARK: Schedule

    /// The repeat and the slots: "Every day · Evening", "Every week on Mon, Thu · Anytime".
    static func schedule(_ version: RuleVersion, slots: [Slot], locale: Locale = .current) -> String {
        let names = version.slotIds.compactMap { id in slots.first { $0.id == id }?.name }
        let repeats = repeatText(version, locale: locale)
        guard !names.isEmpty else { return repeats }
        let joined = names.formatted(.list(type: .and, width: .narrow).locale(locale))
        return String(localized: "\(repeats) · \(joined)", bundle: .module, locale: locale)
    }

    static func repeatText(_ version: RuleVersion, locale: Locale = .current) -> String {
        if version.anchor == .floating {
            return switch version.pattern {
            case .days(let every, _): String(localized: "\(every) days after it’s done", bundle: .module, locale: locale)
            case .weeks(let every, _, _): String(localized: "\(every) weeks after it’s done", bundle: .module, locale: locale)
            case .months(let every, _, _): String(localized: "\(every) months after it’s done", bundle: .module, locale: locale)
            case .once: String(localized: "Once", bundle: .module, locale: locale)
            }
        }
        switch version.pattern {
        case .once(nil):
            return String(localized: "Once", bundle: .module, locale: locale)
        case .once(let date?):
            let day = TodayCopy.format(date, Date.FormatStyle(locale: locale, timeZone: .gmt).month(.abbreviated).day())
            return String(localized: "Once, \(day)", bundle: .module, locale: locale)
        case .days(let every, _):
            return String(localized: "Every \(every) days", bundle: .module, locale: locale)
        case .weeks(let every, let weekdays, _):
            let style = Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.abbreviated)
            // Weeks run Sunday to Saturday (DM-23).
            let days = Weekday.allCases.filter(weekdays.contains).map { TodayCopy.format(sampleDate($0), style) }
            let list = days.formatted(.list(type: .and, width: .narrow).locale(locale))
            return String(localized: "Every \(every) weeks on \(list)", bundle: .module, locale: locale)
        case .months(let every, let monthDay, _):
            let on = monthDay.map { day(of: $0, locale: locale) } ?? ""
            return String(localized: "Every \(every) months on \(on)", bundle: .module, locale: locale)
        }
    }

    /// "day 15", or "the first Saturday".
    static func day(of monthDay: MonthDay, locale: Locale) -> String {
        switch monthDay {
        case .day(let k):
            return String(localized: "day \(k)", bundle: .module, locale: locale)
        case .weekday(let ordinal, let weekday):
            let name = TodayCopy.format(sampleDate(weekday), Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.wide))
            return switch ordinal {
            case .first: String(localized: "the first \(name)", bundle: .module, locale: locale)
            case .second: String(localized: "the second \(name)", bundle: .module, locale: locale)
            case .third: String(localized: "the third \(name)", bundle: .module, locale: locale)
            case .fourth: String(localized: "the fourth \(name)", bundle: .module, locale: locale)
            case .last: String(localized: "the last \(name)", bundle: .module, locale: locale)
            }
        }
    }

    /// A date that falls on `weekday`, to format the weekday's name.
    static func sampleDate(_ weekday: Weekday) -> LogicalDate {
        // 2026-09-27 was a Sunday.
        LogicalDate(year: 2026, month: 9, day: 27) + (weekday.rawValue - Weekday.sunday.rawValue)
    }

    // MARK: Stat (§5.9)

    /// "5 in a row", "No streak yet", "Every 7 days on average".
    static func stat(_ stat: TaskStat, locale: Locale = .current) -> String {
        switch stat {
        case .streak(0):
            return String(localized: "No streak yet", bundle: .module, locale: locale)
        case .streak(let count):
            return String(localized: "\(count) in a row", bundle: .module, locale: locale)
        case .averageInterval(let days):
            let rounded = (days * 10).rounded() / 10
            if rounded == 1 { return String(localized: "Every day on average", bundle: .module, locale: locale) }
            let number = rounded.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
            return String(localized: "Every \(number) days on average", bundle: .module, locale: locale)
        }
    }

    // MARK: History grid

    /// "Tue, Oct 27"
    static func cellDay(_ date: LogicalDate, locale: Locale = .current) -> String {
        TodayCopy.format(date, Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.abbreviated).month(.abbreviated).day())
    }

    /// VoiceOver for one day in the backfill window: "Tue, Oct 27, done".
    static func dayLabel(_ date: LogicalDate, _ mark: HistoryMark, locale: Locale = .current) -> String {
        let day = cellDay(date, locale: locale)
        return switch mark {
        case .done: String(localized: "\(day), done", bundle: .module, locale: locale)
        case .someSlots: String(localized: "\(day), some slots done", bundle: .module, locale: locale)
        case .skipped: String(localized: "\(day), skipped", bundle: .module, locale: locale)
        case .missed: String(localized: "\(day), missed", bundle: .module, locale: locale)
        case .none: String(localized: "\(day), nothing recorded", bundle: .module, locale: locale)
        }
    }

    /// VoiceOver for an older week: "Week of Oct 4, 6 of 7 done". Counts the days with a mark.
    static func weekLabel(_ start: LogicalDate, marks: [HistoryMark], locale: Locale = .current) -> String {
        let week = TodayCopy.format(start, Date.FormatStyle(locale: locale, timeZone: .gmt).month(.abbreviated).day())
        let marked = marks.count { $0 != .none }
        guard marked > 0 else { return String(localized: "Week of \(week), nothing recorded", bundle: .module, locale: locale) }
        let done = marks.count { $0 == .done }
        return String(localized: "Week of \(week), \(done) of \(marked) done", bundle: .module, locale: locale)
    }

    // MARK: Recent (FR-20)

    /// "Done", "Skipped", "Snoozed until Sat": the weekday if it's back within six days of the snooze.
    static func recentTitle(_ action: OccurrenceAction, locale: Locale = .current) -> String {
        switch action.kind {
        case .complete: return String(localized: "Done", bundle: .module, locale: locale)
        case .skip: return String(localized: "Skipped", bundle: .module, locale: locale)
        case .snooze:
            guard let until = action.snoozeUntil else { return String(localized: "Snooze", bundle: .module, locale: locale) }
            let day = TodayCopy.shortDay(until, today: action.actedOn, locale: locale)
            return String(localized: "Snoozed until \(day)", bundle: .module, locale: locale)
        }
    }

    /// The day it counts for, and the slot when the task has several: "Tue, Oct 27 · Morning".
    static func recentDetail(_ action: OccurrenceAction, slotName: String?, locale: Locale = .current) -> String {
        let day = cellDay(action.actedOn, locale: locale)
        guard let slotName else { return day }
        return String(localized: "\(day) · \(slotName)", bundle: .module, locale: locale)
    }

    /// VoiceOver for a recent action: "Done, Tue, Oct 27 · Morning, undone".
    static func recentLabel(_ action: OccurrenceAction, slotName: String?, locale: Locale = .current) -> String {
        let title = recentTitle(action, locale: locale)
        let detail = recentDetail(action, slotName: slotName, locale: locale)
        return action.isRevoked
            ? String(localized: "\(title), \(detail), undone", bundle: .module, locale: locale)
            : String(localized: "\(title), \(detail)", bundle: .module, locale: locale)
    }
}

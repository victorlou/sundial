import Domain
import Foundation

/// The editor's words for the domain's values (design §5).
enum EditorCopy {
    static func name(_ preset: Preset?) -> String {
        switch preset {
        case .habit: L("Habit")
        case .routineChore: L("Routine chore")
        case .everySoOften: L("Every so often")
        case .niceToDo: L("Nice to do")
        case .toDo: L("To-do")
        case nil: L("Custom")
        }
    }

    /// The one-line explanation under each kind.
    static func explanation(_ preset: Preset?) -> String {
        switch preset {
        case .habit: L("Something you mean to keep up. Missed days count.")
        case .routineChore: L("On a schedule. If missed, it waits for you.")
        case .everySoOften: L("Comes back a while after you last did it.")
        case .niceToDo: L("On a schedule. If missed, it lets it go.")
        case .toDo: L("Once. It waits until it’s done.")
        case nil: L("Your own mix of repeat and If missed.")
        }
    }

    static func name(_ policy: MissPolicy) -> String {
        switch policy {
        case .vanish: L("Let it go")
        case .markMissed: L("Count as missed")
        case .carryOver: L("Carry over")
        }
    }

    static func name(_ unit: TaskForm.Unit) -> String {
        switch unit {
        case .day: L("Days")
        case .week: L("Weeks")
        case .month: L("Months")
        }
    }

    static func every(_ count: Int, _ unit: TaskForm.Unit) -> String {
        switch unit {
        case .day: String(localized: "Every \(count) days", bundle: .module)
        case .week: String(localized: "Every \(count) weeks", bundle: .module)
        case .month: String(localized: "Every \(count) months", bundle: .module)
        }
    }

    static func name(_ ordinal: WeekdayOrdinal) -> String {
        switch ordinal {
        case .first: L("First")
        case .second: L("Second")
        case .third: L("Third")
        case .fourth: L("Fourth")
        case .last: L("Last")
        }
    }

    static let ordinals: [WeekdayOrdinal] = [.first, .second, .third, .fourth, .last]

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        return calendar
    }

    /// A weekday's full name, from the user's locale.
    static func name(_ weekday: Weekday) -> String {
        calendar.standaloneWeekdaySymbols[weekday.rawValue - 1]
    }

    /// One or two letters, for the weekday buttons.
    static func initial(_ weekday: Weekday) -> String {
        calendar.veryShortStandaloneWeekdaySymbols[weekday.rawValue - 1]
    }
}

extension LogicalDate {
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    /// Noon on this date where the user is, for a DatePicker.
    var pickerDate: Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .now
    }

    /// The date a DatePicker shows, where the user is.
    init(pickerDate date: Date) {
        let parts = Self.calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }
}

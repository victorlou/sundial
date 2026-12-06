import Domain

/// `rule_versions.pattern`, one JSON value (DM-27). A PATCH replaces it whole, so two devices' edits can't
/// merge into half of each pattern (C5).
///
/// ```
/// {"kind":"once","date":"2026-10-01"}            {"kind":"once"}  (undated)
/// {"kind":"days","every":3,"start":"2026-09-28"}
/// {"kind":"weeks","every":1,"weekdays":["mon","thu"],"start":"2026-09-28"}
/// {"kind":"months","every":1,"day":31,"start":"2026-09-28"}
/// {"kind":"months","every":1,"ordinal":"first","weekday":"sat","start":"2026-09-28"}
/// {"kind":"months","every":2,"start":"2026-09-28"}  (floating: no day)
/// ```
struct PatternJSON: Codable, Equatable {
    var kind: String
    var date: String?
    var every: Int?
    var start: String?
    var weekdays: [String]?
    var day: Int?
    var ordinal: String?
    var weekday: String?

    private static let weekdayNames: [Weekday: String] = [
        .sunday: "sun", .monday: "mon", .tuesday: "tue", .wednesday: "wed", .thursday: "thu", .friday: "fri", .saturday: "sat",
    ]
    private static let ordinalNames: [WeekdayOrdinal: String] = [
        .first: "first", .second: "second", .third: "third", .fourth: "fourth", .last: "last",
    ]

    init(_ pattern: Pattern) {
        switch pattern {
        case .once(let date):
            kind = "once"
            self.date = date.map(Stored.date)
        case .days(let every, let start):
            kind = "days"
            self.every = every
            self.start = Stored.date(start)
        case .weeks(let every, let weekdays, let start):
            kind = "weeks"
            self.every = every
            // Sunday first, matching the week (DM-23).
            self.weekdays = weekdays.sorted { $0.rawValue < $1.rawValue }.map { Self.weekdayNames[$0]! }
            self.start = Stored.date(start)
        case .months(let every, let monthDay, let start):
            kind = "months"
            self.every = every
            self.start = Stored.date(start)
            switch monthDay {
            case .day(let k): day = k
            case .weekday(let ordinal, let weekday):
                self.ordinal = Self.ordinalNames[ordinal]
                self.weekday = Self.weekdayNames[weekday]
            case nil: break
            }
        }
    }

    func pattern() throws -> Pattern {
        func every() throws -> Int {
            guard let every = self.every else { throw DecodingFailure("Pattern \(kind) needs every") }
            return every
        }
        func start() throws -> LogicalDate { try Stored.requiredDate(self.start, "pattern.start") }
        switch kind {
        case "once":
            return .once(date: try Stored.date(date))
        case "days":
            return .days(every: try every(), start: try start())
        case "weeks":
            return .weeks(every: try every(), on: Set(try (weekdays ?? []).map(Self.weekday(named:))), start: try start())
        case "months":
            let monthDay: MonthDay?
            if let day {
                monthDay = .day(day)
            } else if let ordinal, let weekday {
                guard let ordinal = Self.ordinalNames.first(where: { $0.value == ordinal })?.key else {
                    throw DecodingFailure("Unknown ordinal: \(ordinal)")
                }
                monthDay = .weekday(ordinal, try Self.weekday(named: weekday))
            } else {
                monthDay = nil
            }
            return .months(every: try every(), on: monthDay, start: try start())
        default:
            throw DecodingFailure("Unknown pattern kind: \(kind)")
        }
    }

    private static func weekday(named name: String) throws -> Weekday {
        guard let day = weekdayNames.first(where: { $0.value == name })?.key else { throw DecodingFailure("Unknown weekday: \(name)") }
        return day
    }
}

/// `rule_versions.assignment_kind` and `profile_ids` (DM-14, DM-27). `profile_ids` is null for `personal`.
enum AssignmentColumns {
    static func encode(_ assignment: Assignment) -> (kind: String, profileIds: String?) {
        switch assignment {
        case .personal: ("personal", nil)
        case .each(let profiles): ("each", Stored.ids(profiles))
        case .anyOf(let profiles): ("any_of", Stored.ids(profiles))
        }
    }

    static func decode(kind: String?, profileIds: String?) throws -> Assignment {
        switch kind {
        case "personal": .personal
        case "each": .each(try Stored.ids(profileIds, "profile_ids"))
        case "any_of": .anyOf(try Stored.ids(profileIds, "profile_ids"))
        default: throw DecodingFailure("Unknown assignment kind: \(kind ?? "null")")
        }
    }
}

/// `rule_versions.slot_map`: old slot ID → new slot ID, on remap versions only (§5.10).
enum SlotMapColumn {
    static func encode(_ map: [SlotID: SlotID]?) -> String? {
        map.map { map in Stored.json(Dictionary(uniqueKeysWithValues: map.map { ($0.key.rawValue, $0.value.rawValue) })) }
    }

    static func decode(_ text: String?) throws -> [SlotID: SlotID]? {
        guard let text else { return nil }
        let raw = try Stored.json([String: String].self, text, "slot_map")
        return Dictionary(uniqueKeysWithValues: raw.map { (SlotID(rawValue: $0.key), SlotID(rawValue: $0.value)) })
    }
}

import Domain
import Foundation

/// A stored value Data can't read: a corrupt row, or a value written by a newer build.
struct DecodingFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// How domain values are written to and read from columns (see `SundialSchema`).
enum Stored {
    // MARK: Dates and instants

    static func date(_ date: LogicalDate) -> String { date.description }

    static func date(_ text: String?) throws -> LogicalDate? {
        guard let text else { return nil }
        guard let date = LogicalDate(text) else { throw DecodingFailure("Not a logical date: \(text)") }
        return date
    }

    static func requiredDate(_ text: String?, _ column: String) throws -> LogicalDate {
        guard let date = try date(text) else { throw DecodingFailure("Missing \(column)") }
        return date
    }

    static func instant(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted))
    }

    // MARK: IDs

    static func newID() -> String { UUID().uuidString.lowercased() }

    // MARK: JSON

    static func json<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Encoding plain DTOs of strings and numbers can't fail.
        return String(decoding: try! encoder.encode(value), as: UTF8.self)
    }

    static func json<T: Decodable>(_ type: T.Type, _ text: String?, _ column: String) throws -> T {
        guard let text else { throw DecodingFailure("Missing \(column)") }
        do {
            return try JSONDecoder().decode(type, from: Data(text.utf8))
        } catch {
            throw DecodingFailure("Unreadable \(column): \(text)")
        }
    }

    static func ids<Tag>(_ ids: [EntityID<Tag>]) -> String { json(ids.map(\.rawValue)) }

    static func ids<Tag>(_ text: String?, _ column: String) throws -> [EntityID<Tag>] {
        try json([String].self, text, column).map(EntityID.init(rawValue:))
    }

    // MARK: Enums (snake_case strings)

    static func text(_ kind: ActionKind) -> String {
        switch kind {
        case .complete: "complete"
        case .skip: "skip"
        case .snooze: "snooze"
        }
    }

    static func actionKind(_ text: String?) throws -> ActionKind {
        switch text {
        case "complete": .complete
        case "skip": .skip
        case "snooze": .snooze
        default: throw DecodingFailure("Unknown action kind: \(text ?? "null")")
        }
    }

    static func text(_ anchor: Anchor) -> String {
        switch anchor {
        case .fixed: "fixed"
        case .floating: "floating"
        }
    }

    static func anchor(_ text: String?) throws -> Anchor {
        switch text {
        case "fixed": .fixed
        case "floating": .floating
        default: throw DecodingFailure("Unknown anchor: \(text ?? "null")")
        }
    }

    static func text(_ policy: MissPolicy) -> String {
        switch policy {
        case .vanish: "vanish"
        case .markMissed: "mark_missed"
        case .carryOver: "carry_over"
        }
    }

    static func missPolicy(_ text: String?) throws -> MissPolicy {
        switch text {
        case "vanish": .vanish
        case "mark_missed": .markMissed
        case "carry_over": .carryOver
        default: throw DecodingFailure("Unknown miss policy: \(text ?? "null")")
        }
    }

    static func text(_ capability: Capability) -> String {
        switch capability {
        case .manageHouseholdTasks: "manage_household_tasks"
        case .manageMembers: "manage_members"
        case .actForOthers: "act_for_others"
        case .manageRewards: "manage_rewards"
        }
    }

    static func capabilities(_ capabilities: Set<Capability>) -> String {
        json(capabilities.map(text).sorted())
    }

    /// Unknown capabilities, from a newer build, are ignored: they grant nothing this build knows about.
    static func capabilities(_ text: String?) throws -> Set<Capability> {
        let known = Dictionary(uniqueKeysWithValues: Capability.allCases.map { (Self.text($0), $0) })
        return Set(try json([String].self, text, "capabilities").compactMap { known[$0] })
    }
}

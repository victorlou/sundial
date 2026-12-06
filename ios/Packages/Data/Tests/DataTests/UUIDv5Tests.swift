@testable import Data
import Domain
import Foundation
import Testing

@Suite struct UUIDv5Tests {
    /// Vectors from Python's `uuid.uuid5`, which implements the same RFC as Postgres `uuid_generate_v5`.
    @Test func matchesTheReferenceImplementation() throws {
        let dns = try #require(UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8"))
        #expect(UUIDv5.make(namespace: dns, name: "python.org").uuidString.lowercased() == "886313e1-3b8a-5372-9b90-0c9aee199e5d")
    }

    @Test func ruleVersionIDIsTaskAndEffectiveFrom() throws {
        let id = try UUIDv5.ruleVersionID(task: "9f3c2a1e-4b7d-4e2a-9c1f-0a8b6d5e4f3a", effectiveFrom: LogicalDate(year: 2026, month: 9, day: 30))
        #expect(id.rawValue == "6ee8c7d3-43f5-5ab1-8948-daede7329d54")
    }

    @Test func rejectsATaskIDThatIsNotAUUID() {
        #expect(throws: (any Error).self) { try UUIDv5.ruleVersionID(task: "floss", effectiveFrom: LogicalDate(year: 2026, month: 9, day: 30)) }
    }
}

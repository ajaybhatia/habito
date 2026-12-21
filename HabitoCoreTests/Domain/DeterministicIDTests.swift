import Foundation
import Testing

struct DeterministicIDTests {
    @Test func matchesRFC4122SHA1TestVectors() throws {
        let dnsNamespace = try #require(UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8"))

        let pythonOrg = DeterministicID.uuidV5(namespace: dnsNamespace, name: "python.org")
        #expect(pythonOrg.uuidString.lowercased() == "886313e1-3b8a-5372-9b90-0c9aee199e5d")

        let exampleCom = DeterministicID.uuidV5(namespace: dnsNamespace, name: "www.example.com")
        #expect(exampleCom.uuidString.lowercased() == "2ed6657d-e927-568b-95e1-2665a8aea6a2")
    }

    @Test func producesDistinctDeterministicIDsPerNamespaceAndKey() throws {
        let idA = try #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        let idB = try #require(UUID(uuidString: "11111111-2222-3333-4444-555555555556"))
        let day1 = DayKey(year: 2026, month: 12, day: 19)
        let day2 = DayKey(year: 2026, month: 12, day: 20)

        let first = DeterministicID.habitCheckInID(habitID: idA, dayKey: day1)
        let second = DeterministicID.habitCheckInID(habitID: idA, dayKey: day1)
        #expect(first == second)
        #expect(first != DeterministicID.habitCheckInID(habitID: idB, dayKey: day1))
        #expect(first != DeterministicID.habitCheckInID(habitID: idA, dayKey: day2))
        #expect(first != DeterministicID.stepCheckInID(stepID: idA, dayKey: day1))

        // Verify RFC 4122 version (5) and variant (10xx).
        #expect((first.uuid.6 & 0xF0) == 0x50)
        #expect((first.uuid.8 & 0xC0) == 0x80)
    }
}

import Foundation
import Testing
@testable import WhisperDictate

@Suite struct DictionaryRuleCodingTests {
    // Users already have rules stored in this exact shape under the UserDefaults key.
    @Test func decodes_persisted_json_shape() throws {
        let json = """
        [{"id":"6F1C2A3B-4D5E-4F60-8172-93A4B5C6D7E8","trigger":"claude code","replacement":"Claude Code"},
         {"id":"0A1B2C3D-4E5F-4061-8273-A4B5C6D7E8F9","trigger":"em dash","replacement":"—"}]
        """
        let rules = try JSONDecoder().decode([DictionaryRule].self, from: Data(json.utf8))
        #expect(rules.count == 2)
        #expect(rules[0].id == UUID(uuidString: "6F1C2A3B-4D5E-4F60-8172-93A4B5C6D7E8"))
        #expect(rules[0].trigger == "claude code")
        #expect(rules[0].replacement == "Claude Code")
        #expect(rules[1].replacement == "—")
    }

    @Test func encodes_exactly_id_trigger_replacement() throws {
        let id = UUID()
        let data = try JSONEncoder().encode(DictionaryRule(id: id, trigger: "a", replacement: "A"))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["id", "trigger", "replacement"])
        #expect(object["id"] as? String == id.uuidString)
        #expect(object["trigger"] as? String == "a")
        #expect(object["replacement"] as? String == "A")
    }
}

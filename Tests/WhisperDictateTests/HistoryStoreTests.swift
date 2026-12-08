import Testing
import Foundation
@testable import WhisperDictate

/// Each test gets its own directory, so the user's real history.json is never touched.
@MainActor
@Suite final class HistoryStoreTests {
    let dir: URL
    var fileURL: URL { dir.appendingPathComponent("history.json") }

    init() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("HistoryStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: dir) }

    private func record(_ text: String, _ timestamp: Date = Date(), language: String = "en") -> HistoryRecord {
        HistoryRecord(timestamp: timestamp, text: text, words: 1, durationSec: 1,
                      modelName: "base", language: language)
    }

    private func files() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
    }

    @Test func appended_records_survive_a_reload() {
        let store = HistoryStore(fileURL: fileURL)
        store.append(record("a"))
        store.append(record("b"))
        store.waitForPendingWrites()

        #expect(HistoryStore(fileURL: fileURL).records.map(\.text) == ["b", "a"])
    }

    @Test func writes_land_in_order() {
        let store = HistoryStore(fileURL: fileURL)
        for i in 0..<20 { store.append(record("\(i)")) }
        store.delete(store.records[0])
        store.waitForPendingWrites()

        #expect(HistoryStore(fileURL: fileURL).records.count == 19)
    }

    @Test func clear_all_empties_store_and_file() {
        let store = HistoryStore(fileURL: fileURL)
        store.append(record("a"))
        store.clearAll()
        store.waitForPendingWrites()

        #expect(store.records.isEmpty)
        #expect(HistoryStore(fileURL: fileURL).records.isEmpty)
    }

    @Test func unreadable_file_is_moved_aside_before_the_next_write() throws {
        let garbage = Data("not json".utf8)
        try garbage.write(to: fileURL)

        let store = HistoryStore(fileURL: fileURL)
        #expect(store.records.isEmpty)
        let names = try files()
        #expect(names.count == 1)
        let aside = try #require(names.first)
        #expect(aside.hasPrefix("history.unreadable-"))
        #expect(aside.hasSuffix(".json"))
        #expect(try Data(contentsOf: dir.appendingPathComponent(aside)) == garbage)

        store.append(record("new"))
        store.waitForPendingWrites()
        #expect(try Data(contentsOf: dir.appendingPathComponent(aside)) == garbage)
        #expect(HistoryStore(fileURL: fileURL).records.map(\.text) == ["new"])
    }

    @Test func a_language_chip_filters_by_code() {
        let store = HistoryStore(fileURL: fileURL)
        store.append(record("a", language: "de"))
        store.append(record("b", language: "pl"))
        #expect(store.filtered(query: "", chip: "de").map(\.text) == ["a"])
        #expect(store.filtered(query: "", chip: "All").count == 2)
    }

    @Test func top_languages_are_the_three_most_frequent_ties_by_code() {
        let codes = ["pl", "pl", "pl", "en", "en", "fr", "de", "es"]
        let records = codes.map { record($0, language: $0) }
        #expect(HistoryStore.topLanguages(records) == ["pl", "en", "de"])
        #expect(HistoryStore.topLanguages([]).isEmpty)
    }

    @Test func today_chip_uses_the_injected_now() {
        let store = HistoryStore(fileURL: fileURL)
        let earlier = Date().addingTimeInterval(-10 * 86_400)
        store.append(record("old", earlier))

        #expect(store.filtered(query: "", chip: "Today", now: earlier).map(\.text) == ["old"])
        #expect(store.filtered(query: "", chip: "Today", now: Date()).isEmpty)
    }
}

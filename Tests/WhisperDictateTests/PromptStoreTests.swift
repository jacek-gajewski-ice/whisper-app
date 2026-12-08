import Testing
import Foundation
@testable import WhisperDictate

/// PromptStore is `@MainActor`-isolated; mark the suite the same and serialize
/// since each test mutates a UserDefaults suite that all tests share.
@MainActor
@Suite(.serialized) struct PromptStoreTests {
    let defaults: UserDefaults
    static let suiteName = "WhisperDictate.PromptStoreTests"

    init() {
        let d = UserDefaults(suiteName: Self.suiteName)!
        d.removePersistentDomain(forName: Self.suiteName)
        self.defaults = d
    }

    @Test func first_launch_seeds_all_predefined_prompts() {
        let store = PromptStore(defaults: defaults)
        #expect(store.prompts.count == SeededPrompts.all.count)
        #expect(store.prompts.allSatisfy { $0.isPredefined })
    }

    @Test func first_launch_selects_default_prompt() {
        let store = PromptStore(defaults: defaults)
        #expect(store.selectedPromptId == PredefinedPromptIds.default)
    }

    @Test func round_trip_persists_custom_prompts() {
        let store1 = PromptStore(defaults: defaults)
        let custom = CustomPrompt(title: "Pirate", systemText: "Yarr.", icon: "flag")
        store1.add(custom)
        let store2 = PromptStore(defaults: defaults)
        #expect(store2.prompts.contains { $0.title == "Pirate" })
    }

    @Test func edited_seed_marks_customized_and_survives_reseed() {
        let store1 = PromptStore(defaults: defaults)
        var email = store1.prompts.first { $0.id == PredefinedPromptIds.email }!
        email.systemText = "MY EDIT"
        store1.update(email)
        let store2 = PromptStore(defaults: defaults)  // simulates relaunch
        let reloaded = store2.prompts.first { $0.id == PredefinedPromptIds.email }!
        #expect(reloaded.systemText == "MY EDIT")
        #expect(reloaded.isCustomized)
    }

    @Test func unedited_seed_picks_up_latest_definition_on_reseed() throws {
        // Save an old version of a seed (different title/systemText, NOT customized).
        let stale = CustomPrompt(
            id: PredefinedPromptIds.default,
            title: "OldName",
            systemText: "OldText",
            icon: "x.circle",
            isPredefined: true,
            isCustomized: false
        )
        let data = try JSONEncoder().encode([stale])
        defaults.set(data, forKey: Defaults.enhancementCustomPromptsKey)

        let store = PromptStore(defaults: defaults)
        let reloaded = store.prompts.first { $0.id == PredefinedPromptIds.default }!
        let seed = SeededPrompts.all.first { $0.id == PredefinedPromptIds.default }!
        #expect(reloaded.title == seed.title)
        #expect(reloaded.systemText == seed.systemText)
    }

    @Test func reset_to_default_reverts_seed_and_clears_customized_flag() {
        let store = PromptStore(defaults: defaults)
        var email = store.prompts.first { $0.id == PredefinedPromptIds.email }!
        email.systemText = "edited"
        store.update(email)
        store.resetToDefault(id: PredefinedPromptIds.email)
        let reset = store.prompts.first { $0.id == PredefinedPromptIds.email }!
        let seed = SeededPrompts.all.first { $0.id == PredefinedPromptIds.email }!
        #expect(reset.systemText == seed.systemText)
        #expect(!reset.isCustomized)
    }

    @Test func delete_removes_custom_prompt() {
        let store = PromptStore(defaults: defaults)
        let custom = CustomPrompt(title: "Pirate", systemText: "Yarr.", icon: "flag")
        store.add(custom)
        store.delete(id: custom.id)
        #expect(!store.prompts.contains { $0.id == custom.id })
    }

    @Test func setActive_persists() {
        let store1 = PromptStore(defaults: defaults)
        store1.setActive(id: PredefinedPromptIds.slack)
        let store2 = PromptStore(defaults: defaults)
        #expect(store2.selectedPromptId == PredefinedPromptIds.slack)
    }

    @Test func setActive_to_missing_id_falls_back_to_default_seed() {
        let store = PromptStore(defaults: defaults)
        store.setActive(id: UUID())
        #expect(store.selectedPromptId == PredefinedPromptIds.default)
    }

    @Test func undecodable_prompts_are_copied_aside_before_reseeding() {
        let garbage = Data("not json".utf8)
        defaults.set(garbage, forKey: Defaults.enhancementCustomPromptsKey)

        let store = PromptStore(defaults: defaults)
        #expect(store.prompts.count == SeededPrompts.all.count)
        #expect(defaults.data(forKey: Defaults.enhancementUnreadablePromptsKey) == garbage)
    }

    @Test func readable_prompts_leave_no_unreadable_copy() {
        _ = PromptStore(defaults: defaults)
        _ = PromptStore(defaults: defaults)
        #expect(defaults.data(forKey: Defaults.enhancementUnreadablePromptsKey) == nil)
    }

    @Test func delete_is_noop_for_predefined_seed() {
        let store = PromptStore(defaults: defaults)
        let originalCount = store.prompts.count
        store.setActive(id: PredefinedPromptIds.slack)
        store.delete(id: PredefinedPromptIds.slack)
        #expect(store.prompts.count == originalCount)
        #expect(store.prompts.contains { $0.id == PredefinedPromptIds.slack })
        #expect(store.selectedPromptId == PredefinedPromptIds.slack)
    }
}

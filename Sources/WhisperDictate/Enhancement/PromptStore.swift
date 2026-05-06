import Foundation
import SwiftUI

@MainActor
final class PromptStore: ObservableObject {
    @Published private(set) var prompts: [CustomPrompt] = []
    @Published private(set) var selectedPromptId: UUID?

    private let defaults: UserDefaults
    private let log = Log.category("PromptStore")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadAndReseed()
        loadOrPickSelection()
    }

    var activePrompt: CustomPrompt? {
        guard let id = selectedPromptId else { return nil }
        return prompts.first(where: { $0.id == id })
    }

    func add(_ prompt: CustomPrompt) {
        prompts.append(prompt)
        save()
    }

    func update(_ prompt: CustomPrompt) {
        guard let idx = prompts.firstIndex(where: { $0.id == prompt.id }) else { return }
        var updated = prompt
        if updated.isPredefined { updated.isCustomized = true }
        prompts[idx] = updated
        save()
    }

    func delete(id: UUID) {
        guard let prompt = prompts.first(where: { $0.id == id }), !prompt.isPredefined else { return }
        prompts.removeAll { $0.id == id }
        if selectedPromptId == id { setActive(id: PredefinedPromptIds.default) }
        save()
    }

    func resetToDefault(id: UUID) {
        guard let seed = SeededPrompts.all.first(where: { $0.id == id }),
              let idx = prompts.firstIndex(where: { $0.id == id }) else { return }
        prompts[idx] = seed
        save()
    }

    func setActive(id: UUID) {
        if prompts.contains(where: { $0.id == id }) {
            selectedPromptId = id
        } else {
            selectedPromptId = PredefinedPromptIds.default
        }
        if let active = selectedPromptId {
            // Production write: callers read selectedPromptId via
            // `Defaults.enhancementSelectedPromptId` without holding a store
            // reference (e.g. `DictationController.makeProvider`).
            Defaults.setEnhancementSelectedPromptId(active)
            // Mirror to the injected defaults instance so tests using a
            // non-standard UserDefaults suite see the same value.
            defaults.set(active.uuidString, forKey: Defaults.enhancementSelectedPromptIdKey)
        }
    }

    // MARK: - Persistence

    private func loadAndReseed() {
        var loaded: [CustomPrompt] = []
        if let data = defaults.data(forKey: Defaults.enhancementCustomPromptsKey),
           let decoded = try? JSONDecoder().decode([CustomPrompt].self, from: data) {
            loaded = decoded
        }

        // Reseed: for each predefined seed, ensure presence and refresh
        // title/systemText/icon if user hasn't customized.
        for seed in SeededPrompts.all {
            if let idx = loaded.firstIndex(where: { $0.id == seed.id }) {
                if !loaded[idx].isCustomized {
                    loaded[idx].title = seed.title
                    loaded[idx].systemText = seed.systemText
                    loaded[idx].icon = seed.icon
                    loaded[idx].isPredefined = true
                }
            } else {
                loaded.append(seed)
            }
        }
        prompts = loaded
        save()
    }

    private func loadOrPickSelection() {
        let stored = defaults.string(forKey: Defaults.enhancementSelectedPromptIdKey)
            .flatMap(UUID.init(uuidString:))
        if let id = stored, prompts.contains(where: { $0.id == id }) {
            selectedPromptId = id
        } else {
            selectedPromptId = PredefinedPromptIds.default
            defaults.set(PredefinedPromptIds.default.uuidString, forKey: Defaults.enhancementSelectedPromptIdKey)
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(prompts) else { return }
        defaults.set(data, forKey: Defaults.enhancementCustomPromptsKey)
    }
}

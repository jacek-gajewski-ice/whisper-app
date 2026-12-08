import Testing
@testable import WhisperDictate

@Suite struct EnhancementMessageTests {
    let prompt = CustomPrompt(title: "T", systemText: "Be concise.", icon: "x")

    @Test func user_message_wraps_transcript_in_TRANSCRIPT_tag_with_leading_newline() {
        let user = EnhancementService.buildUserMessage(rawText: "Hello world.")
        #expect(user == "\n<TRANSCRIPT>\nHello world.\n</TRANSCRIPT>")
    }

    @Test func system_message_with_no_context_is_just_prompt_text() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [])
        #expect(sys == "Be concise.")
    }

    @Test func appends_clipboard_block_when_present() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: "copied text", dictionaryRules: [])
        #expect(sys.contains("Be concise."))
        #expect(sys.contains("<CLIPBOARD_CONTEXT note="))
        #expect(sys.contains("copied text"))
        #expect(sys.contains("</CLIPBOARD_CONTEXT>"))
    }

    @Test func omits_clipboard_block_when_empty_string() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: "", dictionaryRules: [])
        #expect(!sys.contains("<CLIPBOARD_CONTEXT>"))
    }

    @Test func appends_selected_text_block_when_present() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: "highlight", clipboardText: nil, dictionaryRules: [])
        #expect(sys.contains("<CURRENTLY_SELECTED_TEXT note="))
        #expect(sys.contains("highlight"))
        #expect(sys.contains("</CURRENTLY_SELECTED_TEXT>"))
    }

    @Test func appends_vocabulary_block_when_rules_present() {
        let rules = [
            DictionaryRule(trigger: "claude code", replacement: "Claude Code"),
            DictionaryRule(trigger: "i c e", replacement: "ICE"),
        ]
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: rules)
        #expect(sys.contains("<CUSTOM_VOCABULARY note="))
        #expect(sys.contains("claude code -> Claude Code"))
        #expect(sys.contains("i c e -> ICE"))
        #expect(sys.contains("</CUSTOM_VOCABULARY>"))
    }

    @Test func truncates_vocabulary_at_100_rules() {
        let rules = (0..<150).map { DictionaryRule(trigger: "t\($0)", replacement: "r\($0)") }
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: rules)
        #expect(sys.contains("t99 -> r99"))
        #expect(!sys.contains("t100 -> r100"))
        #expect(sys.contains("(truncated)"))
    }

    @Test func orders_blocks_selected_then_clipboard_then_vocab() throws {
        let rules = [DictionaryRule(trigger: "a", replacement: "A")]
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: "S", clipboardText: "C", dictionaryRules: rules)
        let selIdx = try #require(sys.range(of: "<CURRENTLY_SELECTED_TEXT ")).lowerBound
        let clipIdx = try #require(sys.range(of: "<CLIPBOARD_CONTEXT ")).lowerBound
        let vocabIdx = try #require(sys.range(of: "<CUSTOM_VOCABULARY ")).lowerBound
        #expect(selIdx < clipIdx)
        #expect(clipIdx < vocabIdx)
    }

    @Test func appends_polish_language_lock_when_language_is_pl() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [], language: "pl")
        #expect(sys.contains("Be concise."))
        #expect(sys.contains("LANGUAGE:"))
        #expect(sys.contains("Polish"))
        #expect(sys.contains("MUST be in Polish"))
    }

    @Test func appends_english_language_lock_when_language_is_en() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [], language: "en")
        #expect(sys.contains("LANGUAGE:"))
        #expect(sys.contains("MUST be in English"))
    }

    @Test func no_language_lock_when_language_is_auto() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [], language: "auto")
        #expect(!sys.contains("LANGUAGE:"))
    }

    @Test func other_fixed_languages_get_the_generic_lock() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [], language: "de")
        #expect(sys.contains("LANGUAGE: The user is dictating in German."))
        #expect(sys.contains("MUST be in German"))
        #expect(sys.contains("do not translate or switch languages."))
    }

    @Test func no_language_lock_for_a_code_whisper_does_not_know() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [], language: "xx")
        #expect(!sys.contains("LANGUAGE:"))
    }

    @Test func no_language_lock_when_language_is_nil() {
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: nil, clipboardText: nil, dictionaryRules: [])
        #expect(!sys.contains("LANGUAGE:"))
    }

    @Test func language_lock_comes_after_context_blocks() throws {
        let rules = [DictionaryRule(trigger: "a", replacement: "A")]
        let sys = EnhancementService.buildSystemMessage(
            prompt: prompt, selectedText: "S", clipboardText: "C", dictionaryRules: rules, language: "pl")
        let vocabIdx = try #require(sys.range(of: "<CUSTOM_VOCABULARY ")).lowerBound
        let langIdx = try #require(sys.range(of: "LANGUAGE:")).lowerBound
        #expect(vocabIdx < langIdx)
    }
}

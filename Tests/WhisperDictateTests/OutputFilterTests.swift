import Testing
@testable import WhisperDictate

@Suite struct OutputFilterTests {
    @Test func passes_through_text_without_tags() {
        #expect(OutputFilter.filter("Hello world.") == "Hello world.")
    }

    @Test func strips_thinking_block() {
        #expect(OutputFilter.filter("<thinking>scratch</thinking>Hello.") == "Hello.")
    }

    @Test func strips_think_block() {
        #expect(OutputFilter.filter("<think>x</think>ok") == "ok")
    }

    @Test func strips_reasoning_block() {
        #expect(OutputFilter.filter("<reasoning>r</reasoning>ok") == "ok")
    }

    @Test func strips_multiline_block() {
        let input = """
        <thinking>
        line 1
        line 2
        </thinking>
        Final answer.
        """
        #expect(OutputFilter.filter(input) == "Final answer.")
    }

    @Test func strips_multiple_blocks() {
        #expect(OutputFilter.filter("<thinking>a</thinking>X<think>b</think>Y") == "XY")
    }

    @Test func trims_outer_whitespace() {
        #expect(OutputFilter.filter("\n\n  Hello.  \n") == "Hello.")
    }

    @Test func empty_sentinel_maps_to_empty_string() {
        #expect(OutputFilter.filter("EMPTY") == "")
        #expect(OutputFilter.filter("  EMPTY  \n") == "")
    }

    @Test func empty_sentinel_only_when_alone() {
        // Substring "EMPTY" inside real output must not collapse.
        #expect(OutputFilter.filter("The list is EMPTY today.") == "The list is EMPTY today.")
        #expect(OutputFilter.filter("EMPTY string handling") == "EMPTY string handling")
    }

    @Test func strips_matched_outer_double_quotes() {
        #expect(OutputFilter.filter("\"Hello, world.\"") == "Hello, world.")
    }

    @Test func strips_matched_outer_single_quotes() {
        #expect(OutputFilter.filter("'Hello.'") == "Hello.")
    }

    @Test func leaves_inner_quotes_alone() {
        #expect(OutputFilter.filter("She said \"hi\".") == "She said \"hi\".")
    }

    @Test func leaves_unmatched_quotes_alone() {
        #expect(OutputFilter.filter("\"unbalanced") == "\"unbalanced")
        #expect(OutputFilter.filter("unbalanced\"") == "unbalanced\"")
    }

    @Test func empty_sentinel_runs_after_thinking_strip() {
        #expect(OutputFilter.filter("<thinking>scratch</thinking>EMPTY") == "")
    }
}

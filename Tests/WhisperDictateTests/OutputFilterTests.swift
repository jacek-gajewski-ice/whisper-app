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
}

import Testing
@testable import WhisperDictate

@Suite struct DashboardWPMDeltaTextTests {
    @Test func zero_delta_is_no_delta() {
        #expect(DashboardPanel.wpmDeltaText(0) == "—")
    }

    @Test func a_delta_that_rounds_to_zero_is_no_delta() {
        #expect(DashboardPanel.wpmDeltaText(0.04) == "—")
        #expect(DashboardPanel.wpmDeltaText(-0.04) == "—")
    }

    @Test func visible_deltas_keep_their_sign() {
        #expect(DashboardPanel.wpmDeltaText(0.06) == "+0.1")
        #expect(DashboardPanel.wpmDeltaText(-2.3) == "-2.3")
        #expect(DashboardPanel.wpmDeltaText(12.3) == "+12.3")
    }
}

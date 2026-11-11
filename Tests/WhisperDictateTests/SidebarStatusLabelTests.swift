import Testing
@testable import WhisperDictate

@Suite struct SidebarStatusLabelTests {
    @Test func bundle_version_is_shown_with_v_prefix() {
        #expect(Sidebar.statusLabel(version: "1.0.1") == "Ready · v1.0.1")
    }

    @Test func missing_version_shows_ready_only() {
        #expect(Sidebar.statusLabel(version: nil) == "Ready")
    }

    @Test func empty_version_shows_ready_only() {
        #expect(Sidebar.statusLabel(version: "") == "Ready")
    }
}

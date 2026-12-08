import Testing
import Foundation
@testable import WhisperDictate

@Suite struct SetupStatusTests {
    private static let all = SetupStatus(micGranted: true, inputMonitoringGranted: true,
                                         accessibilityGranted: true, modelInstalled: true, whisperCliFound: true)

    @Test func complete_only_when_nothing_is_missing() {
        #expect(Self.all.isComplete)
        #expect(Self.all.missing.isEmpty)
        var s = Self.all
        s.accessibilityGranted = false
        #expect(!s.isComplete)
        #expect(s.missing == [.accessibility])
    }

    @Test func missing_lists_items_in_order_with_their_pages() {
        let none = SetupStatus(micGranted: false, inputMonitoringGranted: false,
                               accessibilityGranted: false, modelInstalled: false, whisperCliFound: false)
        #expect(none.missing == [.microphone, .inputMonitoring, .accessibility, .model, .whisperCli])
        #expect(none.missing.map(\.route) == [.permissions, .permissions, .permissions, .models, .settings])
    }

    @Test func dictation_is_blocked_only_by_model_or_whisper_cli() {
        var s = Self.all
        s.micGranted = false
        s.accessibilityGranted = false
        #expect(s.dictationBlocker(modelPath: "/m.bin", whisperCliPath: "/cli") == nil)

        s.modelInstalled = false
        let model = s.dictationBlocker(modelPath: "/m.bin", whisperCliPath: "/cli")
        #expect(model?.contains("/m.bin") == true)
        #expect(model?.contains("AI Models") == true)

        s.modelInstalled = true
        s.whisperCliFound = false
        let cli = s.dictationBlocker(modelPath: "/m.bin", whisperCliPath: "/cli")
        #expect(cli?.contains("/cli") == true)
        #expect(cli?.contains("Settings") == true)
    }

    @Test func a_truncated_catalog_model_does_not_count_as_installed() {
        #expect(SetupStatus.isModelInstalled(exists: true, filename: "ggml-base.bin", sizeBytes: 147_964_211))
        #expect(!SetupStatus.isModelInstalled(exists: true, filename: "ggml-base.bin", sizeBytes: 83_456_000))
        #expect(!SetupStatus.isModelInstalled(exists: false, filename: "ggml-base.bin", sizeBytes: 0))
        #expect(SetupStatus.isModelInstalled(exists: true, filename: "custom.bin", sizeBytes: 10))
    }
}

/// Each test uses its own UserDefaults suite and temp directory.
@Suite final class ModelAutoSelectTests {
    let dir: URL
    let suite = "ModelAutoSelectTests-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelAutoSelectTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)!
    }

    deinit {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func a_download_is_selected_when_the_configured_model_is_missing() {
        defaults.set(dir.appendingPathComponent("missing.bin").path, forKey: Defaults.modelPathKey)
        let downloaded = dir.appendingPathComponent("ggml-tiny.bin")
        ModelDownloader.selectIfConfiguredMissing(downloaded, defaults: defaults)
        #expect(defaults.string(forKey: Defaults.modelPathKey) == downloaded.path)
    }

    @Test func a_download_replaces_a_truncated_configured_model() throws {
        let truncated = dir.appendingPathComponent("ggml-base.bin")
        try Data([0]).write(to: truncated)
        defaults.set(truncated.path, forKey: Defaults.modelPathKey)
        let downloaded = dir.appendingPathComponent("ggml-tiny.bin")
        ModelDownloader.selectIfConfiguredMissing(downloaded, defaults: defaults)
        #expect(defaults.string(forKey: Defaults.modelPathKey) == downloaded.path)
    }

    @Test func an_existing_configured_model_is_kept() throws {
        let configured = dir.appendingPathComponent("mine.bin")
        try Data([0]).write(to: configured)
        defaults.set(configured.path, forKey: Defaults.modelPathKey)
        ModelDownloader.selectIfConfiguredMissing(dir.appendingPathComponent("ggml-tiny.bin"), defaults: defaults)
        #expect(defaults.string(forKey: Defaults.modelPathKey) == configured.path)
    }
}

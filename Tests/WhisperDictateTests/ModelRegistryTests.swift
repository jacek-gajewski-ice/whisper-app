import Testing
import Foundation
@testable import WhisperDictate

@Suite("ModelRegistry VAD filtering")
struct ModelRegistryVADTests {
    @Test func sileroModelIsVAD() {
        #expect(ModelRegistry.isVADFile("ggml-silero-v5.1.2.bin"))
    }

    @Test func vadMatchIsCaseInsensitive() {
        #expect(ModelRegistry.isVADFile("GGML-Silero-v6.2.0.BIN"))
    }

    @Test func whisperModelIsNotVAD() {
        #expect(!ModelRegistry.isVADFile("ggml-large-v3-turbo.bin"))
        #expect(!ModelRegistry.isVADFile("ggml-base.bin"))
    }

    @Test func scanSkipsVADAndNonBinFiles() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelRegistryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["ggml-base.bin", "ggml-silero-v5.1.2.bin", "CACHEDIR.TAG"] {
            try Data("x".utf8).write(to: dir.appendingPathComponent(name))
        }

        let names = ModelRegistry.scan(directory: dir).map(\.lastPathComponent)

        #expect(names == ["ggml-base.bin"])
    }

    @Test func vadModelIsTheLastSileroFileByName() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelRegistryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(ModelRegistry.vadModel(in: dir) == nil)
        for name in ["ggml-base.bin", "ggml-silero-v5.1.2.bin", "ggml-silero-v6.2.0.bin", "ggml-silero-notes.txt"] {
            try Data("x".utf8).write(to: dir.appendingPathComponent(name))
        }

        #expect(ModelRegistry.vadModel(in: dir)?.lastPathComponent == "ggml-silero-v6.2.0.bin")
        #expect(ModelRegistry.vadModel(in: dir.appendingPathComponent("missing")) == nil)
    }
}

@Suite("ModelRegistry incomplete downloads")
struct ModelRegistryIncompleteTests {
    // Catalog size of ggml-base.bin; boundary values are 90% of it rounded either way.
    private let base: Int64 = 147_964_211

    @Test func fullSizeIsComplete() {
        #expect(!ModelRegistry.isIncomplete(filename: "ggml-base.bin", sizeBytes: base))
    }

    @Test func slightlyBelowCatalogIsComplete() {
        #expect(!ModelRegistry.isIncomplete(filename: "ggml-base.bin", sizeBytes: 147_951_465))
    }

    @Test func atThresholdIsComplete() {
        #expect(!ModelRegistry.isIncomplete(filename: "ggml-base.bin", sizeBytes: 133_167_790))
    }

    @Test func justBelowThresholdIsIncomplete() {
        #expect(ModelRegistry.isIncomplete(filename: "ggml-base.bin", sizeBytes: 133_167_789))
    }

    @Test func truncatedDownloadIsIncomplete() {
        #expect(ModelRegistry.isIncomplete(filename: "ggml-base.bin", sizeBytes: 83_456_000))
    }

    @Test func zeroByteCatalogFileIsIncomplete() {
        #expect(ModelRegistry.isIncomplete(filename: "ggml-base.bin", sizeBytes: 0))
    }

    @Test func exactMatchIsCaseInsensitive() {
        #expect(ModelRegistry.isIncomplete(filename: "GGML-Base.BIN", sizeBytes: 83_456_000))
    }

    @Test func quantizedVariantIsNotIncomplete() {
        #expect(!ModelRegistry.isIncomplete(filename: "ggml-large-v3-turbo-q5_0.bin", sizeBytes: 574_041_195))
    }

    @Test func unknownFileIsNotIncomplete() {
        #expect(!ModelRegistry.isIncomplete(filename: "my-custom-model.bin", sizeBytes: 0))
    }
}

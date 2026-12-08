import Testing
import Foundation
import AppKit
@testable import WhisperDictate

/// Snapshot / restore against a uniquely named pasteboard, so the user's
/// clipboard is never touched. The Accessibility check and ⌘V live in
/// `pasteText` and are not exercised here.
@Suite(.serialized) struct PasterRestoreTests {
    private static let custom = NSPasteboard.PasteboardType("com.gajewskij.WhisperDictate.test")

    private func withPasteboard(_ body: (NSPasteboard) async throws -> Void) async rethrows {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        try await body(pb)
    }

    private func seed(_ pb: NSPasteboard) {
        pb.clearContents()
        let a = NSPasteboardItem()
        a.setString("original", forType: .string)
        a.setData(Data([1, 2, 3]), forType: Self.custom)
        let b = NSPasteboardItem()
        b.setString("second item", forType: .string)
        pb.writeObjects([a, b])
    }

    private func settle() async throws {
        try await Task.sleep(nanoseconds: 150_000_000)
    }

    @Test func restores_every_item_and_type_after_delay() async throws {
        try await withPasteboard { pb in
            seed(pb)
            let paster = Paster(pasteboard: pb, restoreDelay: 0.05)
            paster.writeForPaste("transcript", restore: true)
            #expect(pb.string(forType: .string) == "transcript")
            #expect(pb.types?.contains(Paster.transientType) == true)
            paster.scheduleRestore()
            #expect(pb.string(forType: .string) == "transcript")
            try await settle()
            let items = pb.pasteboardItems ?? []
            #expect(items.count == 2)
            #expect(items.first?.string(forType: .string) == "original")
            #expect(items.first?.data(forType: Self.custom) == Data([1, 2, 3]))
            #expect(items.last?.string(forType: .string) == "second item")
            #expect(pb.types?.contains(Paster.transientType) != true)
        }
    }

    @Test func does_not_restore_when_user_copied_meanwhile() async throws {
        try await withPasteboard { pb in
            seed(pb)
            let paster = Paster(pasteboard: pb, restoreDelay: 0.05)
            paster.writeForPaste("transcript", restore: true)
            paster.scheduleRestore()
            pb.clearContents()
            pb.setString("user copy", forType: .string)
            try await settle()
            #expect(pb.string(forType: .string) == "user copy")
        }
    }

    @Test func back_to_back_pastes_restore_the_original() async throws {
        try await withPasteboard { pb in
            seed(pb)
            let paster = Paster(pasteboard: pb, restoreDelay: 0.05)
            paster.writeForPaste("first", restore: true)
            paster.scheduleRestore()
            paster.writeForPaste("second", restore: true)
            paster.scheduleRestore()
            try await settle()
            #expect(pb.pasteboardItems?.first?.string(forType: .string) == "original")
        }
    }

    @Test func restore_off_writes_plain_text_and_keeps_it() async throws {
        try await withPasteboard { pb in
            seed(pb)
            let paster = Paster(pasteboard: pb, restoreDelay: 0.05)
            paster.writeForPaste("transcript", restore: false)
            #expect(pb.types?.contains(Paster.transientType) != true)
            paster.scheduleRestore()
            try await settle()
            #expect(pb.string(forType: .string) == "transcript")
        }
    }

    @Test func copy_only_cancels_a_pending_restore() async throws {
        try await withPasteboard { pb in
            seed(pb)
            let paster = Paster(pasteboard: pb, restoreDelay: 0.05)
            paster.writeForPaste("first", restore: true)
            paster.scheduleRestore()
            paster.copyOnly("copied")
            try await settle()
            #expect(pb.string(forType: .string) == "copied")
        }
    }
}

import Foundation
import os

/// Subprocess-based provider. Args template is `[String]` with `{{user}}` /
/// `{{system}}` placeholders that get substituted into argv slots **without**
/// shell parsing — `Process` dispatches argv directly so we sidestep all
/// quoting/injection concerns.
struct ClaudeCodeCLIClient: EnhancementProvider {
    let args: [String]
    let timeoutSeconds: Int

    init(args: [String], timeoutSeconds: Int = 60) {
        self.args = args
        self.timeoutSeconds = timeoutSeconds
    }

    func enhance(systemMessage: String, userMessage: String, model: String) async throws -> String {
        guard let first = args.first, !first.isEmpty else {
            throw EnhancementError.notConfigured("CLI command not configured")
        }
        let resolved = try resolveBinary(first)
        let substituted = args.dropFirst().map { arg -> String in
            arg.replacingOccurrences(of: "{{user}}", with: userMessage)
               .replacingOccurrences(of: "{{system}}", with: systemMessage)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: resolved)
        proc.arguments = Array(substituted)
        proc.environment = Self.augmentedEnvironment()

        // Set by timeout/cancel; terminationHandler stays the only place that resumes.
        let killReason = OSAllocatedUnfairLock<EnhancementError?>(initialState: nil)
        let kill: @Sendable (EnhancementError) -> Void = { reason in
            guard proc.isRunning else { return }
            killReason.withLock { $0 = $0 ?? reason }
            proc.terminate()
        }
        let timeout = DispatchWorkItem { kill(.timeout) }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe
                // claude waits up to 3s for stdin data when -p is set; redirect
                // to /dev/null so it proceeds immediately.
                proc.standardInput = FileHandle(forReadingAtPath: "/dev/null")

                proc.terminationHandler = { p in
                    timeout.cancel()
                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    let stdout = String(data: outData, encoding: .utf8) ?? ""
                    let stderr = String(data: errData, encoding: .utf8) ?? ""
                    if p.terminationStatus == 0 {
                        cont.resume(returning: stdout.trimmingCharacters(in: .newlines))
                    } else if let reason = killReason.withLock({ $0 }) {
                        cont.resume(throwing: reason)
                    } else {
                        let msg = stderr.isEmpty ? "exit code \(p.terminationStatus)" : stderr
                        cont.resume(throwing: EnhancementError.providerError(msg))
                    }
                }

                do {
                    try proc.run()
                } catch {
                    cont.resume(throwing: EnhancementError.notConfigured(
                        "Failed to spawn \(resolved): \(error.localizedDescription)"))
                    return
                }
                DispatchQueue.global().asyncAfter(
                    deadline: .now() + .seconds(timeoutSeconds), execute: timeout)
                // A cancel that arrived before launch found nothing to kill.
                if Task.isCancelled { kill(.cancelled) }
            }
        } onCancel: {
            kill(.cancelled)
        }
    }

    func verify() async -> (isValid: Bool, message: String?) {
        guard let first = args.first, !first.isEmpty else { return (false, "Command not configured") }
        do {
            let resolved = try resolveBinary(first)
            return (true, "Found at \(resolved)")
        } catch {
            return (false, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Absolute paths are used directly. Bare names go through PATH lookup
    /// using `/usr/bin/which`. Tilde expansion is applied first.
    private func resolveBinary(_ name: String) throws -> String {
        let expanded = (name as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            guard FileManager.default.isExecutableFile(atPath: expanded) else {
                throw EnhancementError.notConfigured("Binary not found at \(expanded)")
            }
            return expanded
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        proc.arguments = [expanded]
        proc.environment = Self.augmentedEnvironment()
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do { try proc.run() } catch {
            throw EnhancementError.notConfigured("Could not run /usr/bin/which: \(error.localizedDescription)")
        }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw EnhancementError.notConfigured("\(expanded) not found in PATH")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let path = (String(data: data, encoding: .utf8) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) else {
            throw EnhancementError.notConfigured("\(expanded) resolved to empty path")
        }
        return path
    }

    /// GUI-launched apps inherit a minimal PATH (no Homebrew, no `~/.local/bin`),
    /// so `which claude` fails and `claude` itself can't shell out to `node`/`git`.
    /// Prepend the standard install locations to whatever the parent PATH is.
    private static func augmentedEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extras = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin"
        env["PATH"] = env["PATH"].map { "\(extras):\($0)" } ?? extras
        return env
    }
}

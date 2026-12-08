import Foundation

/// Downloads whisper.cpp `.bin` models from Hugging Face into
/// `ModelRegistry.defaultDirectory`. Tracks per-filename progress as
/// `@Published` state so SwiftUI rows can show a live progress bar; on
/// success, bumps `completedCount` so an observing panel can refresh its
/// installed list. Owned by the app so downloads outlive the Models page.
final class ModelDownloader: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published private(set) var progress: [String: Double] = [:]
    @Published private(set) var failed: Set<String> = []
    @Published private(set) var completedCount = 0

    private lazy var session: URLSession = {
        URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    }()

    func isDownloading(_ filename: String) -> Bool { progress[filename] != nil }
    func progressFor(_ filename: String) -> Double { progress[filename] ?? 0 }
    func didFail(_ filename: String) -> Bool { failed.contains(filename) }

    func start(_ catalog: CatalogModel) {
        guard !isDownloading(catalog.filename) else { return }
        let dir = ModelRegistry.defaultDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(catalog.filename)

        let task = session.downloadTask(with: catalog.downloadURL)
        // taskDescription is the only stable channel between the delegate
        // callbacks (which run off-main) and the metadata we set here.
        task.taskDescription = "\(catalog.filename)|\(dest.path)"
        progress[catalog.filename] = 0
        failed.remove(catalog.filename)
        task.resume()
    }

    func cancel(_ filename: String) {
        session.getAllTasks { tasks in
            for t in tasks where Self.filename(for: t) == filename {
                t.cancel()
            }
        }
    }

    /// On a fresh install the configured model is missing (or a truncated download), so the first
    /// finished download becomes it. Done here rather than in ModelsPanel because a download outlives the page.
    static func selectIfConfiguredMissing(_ downloaded: URL, defaults: UserDefaults = .standard) {
        let configured = (defaults.string(forKey: Defaults.modelPathKey) ?? Defaults.defaultModelPath).expandingTildeInPath
        let attrs = try? FileManager.default.attributesOfItem(atPath: configured)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard !SetupStatus.isModelInstalled(exists: attrs != nil,
                                            filename: URL(fileURLWithPath: configured).lastPathComponent,
                                            sizeBytes: size) else { return }
        defaults.set(downloaded.path, forKey: Defaults.modelPathKey)
    }

    private static func filename(for task: URLSessionTask) -> String? {
        guard let desc = task.taskDescription else { return nil }
        return desc.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init)
    }

    private static func destURL(for task: URLSessionTask) -> URL? {
        guard let desc = task.taskDescription else { return nil }
        let parts = desc.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return URL(fileURLWithPath: String(parts[1]))
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let filename = Self.filename(for: downloadTask) else { return }
        let frac: Double = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0
        DispatchQueue.main.async { [weak self] in
            // Only update if we still consider this active (cancel may have
            // wiped the entry between threads).
            guard self?.progress[filename] != nil else { return }
            self?.progress[filename] = frac
        }
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let filename = Self.filename(for: downloadTask),
              let dest = Self.destURL(for: downloadTask) else { return }

        // Move synchronously — the temp file at `location` is deleted as soon
        // as this delegate method returns.
        // An HTTP error still "finishes"; don't install the error page as a model.
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        var success = false
        if (200..<300).contains(status) {
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: location, to: dest)
                success = true
            } catch {
                success = false
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.progress.removeValue(forKey: filename)
            if success {
                self.failed.remove(filename)
                Self.selectIfConfiguredMissing(dest)
                self.completedCount += 1
            } else {
                self.failed.insert(filename)
            }
        }
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let error else { return }  // success path lives in didFinishDownloadingTo
        guard let filename = Self.filename(for: task) else { return }
        let cancelled = (error as? URLError)?.code == .cancelled
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.progress.removeValue(forKey: filename)
            if !cancelled {
                self.failed.insert(filename)
            }
        }
    }
}

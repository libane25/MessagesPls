import UIKit
import AVKit
import UniformTypeIdentifiers

// MARK: - Playback progress / resume

struct ProgressEntry: Codable {
    let key: String
    var title: String
    var seconds: Double
    var duration: Double
    var updated: Date
    var posterURL: String?   // optional: old saved entries decode fine
}

final class ProgressStore {
    static let shared = ProgressStore()
    private let defaultsKey = "CineFinder.progress"
    var entries: [ProgressEntry] {
        get {
            guard let d = UserDefaults.standard.data(forKey: defaultsKey),
                  let v = try? JSONDecoder().decode([ProgressEntry].self, from: d) else { return [] }
            return v.sorted { $0.updated > $1.updated }
        }
        set {
            if let d = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(d, forKey: defaultsKey)
            }
        }
    }
    func save(key: String, title: String, seconds: Double, duration: Double,
              posterURL: String? = nil) {
        guard seconds > 5, duration > 0, seconds < duration - 20 else {
            if duration > 0, seconds >= duration - 20 { remove(key: key) }
            return
        }
        let oldPoster = entries.first { $0.key == key }?.posterURL
        var list = entries.filter { $0.key != key }
        list.insert(ProgressEntry(key: key, title: title, seconds: seconds,
                                  duration: duration, updated: Date(),
                                  posterURL: posterURL ?? oldPoster), at: 0)
        entries = Array(list.prefix(50))
    }
    func position(for key: String) -> Double? { entries.first { $0.key == key }?.seconds }
    func remove(key: String) { entries = entries.filter { $0.key != key } }
}

// MARK: - Subtitle cues (overlay)

struct SubtitleCue { let start: Double; let end: Double; let text: String }

final class SubtitleStore {
    static let shared = SubtitleStore()
    var cues: [SubtitleCue] = []
    var label: String?
    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "CineFinder.subtitlesEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "CineFinder.subtitlesEnabled") }
    }
    func load(content: String, label: String) -> Bool {
        let parsed = parseSRT(content)
        guard !parsed.isEmpty else { return false }
        cues = parsed; self.label = label; enabled = true
        return true
    }
    var delay: Double {
        get { UserDefaults.standard.double(forKey: "CineFinder.subtitleDelay") }
        set { UserDefaults.standard.set(newValue, forKey: "CineFinder.subtitleDelay") }
    }
    var fontSize: CGFloat {
        get {
            let v = UserDefaults.standard.double(forKey: "CineFinder.subtitleSize")
            return v > 0 ? CGFloat(v) : 17
        }
        set { UserDefaults.standard.set(Double(newValue), forKey: "CineFinder.subtitleSize") }
    }
    func text(at seconds: Double) -> String? {
        cues.first { seconds >= $0.start && seconds <= $0.end }?.text
    }
}

func parseSRT(_ content: String) -> [SubtitleCue] {
    func time(_ s: String) -> Double {
        let parts = s.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".").split(separator: ":")
        if parts.count == 2, let m = Double(parts[0]), let sec = Double(parts[1]) {
            return m * 60 + sec   // WebVTT mm:ss.mmm
        }
        guard parts.count == 3, let h = Double(parts[0]),
              let m = Double(parts[1]), let sec = Double(parts[2]) else { return 0 }
        return h * 3600 + m * 60 + sec
    }
    var cues: [SubtitleCue] = []
    let blocks = content.replacingOccurrences(of: "\r\n", with: "\n")
        .components(separatedBy: "\n\n")
    for block in blocks {
        let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let idx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
        let times = lines[idx].components(separatedBy: "-->")
        guard times.count == 2 else { continue }
        let text = lines[(idx + 1)...].joined(separator: "\n")
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            cues.append(SubtitleCue(start: time(times[0]), end: time(String(times[1].split(separator: " ").first ?? "")), text: text))
        }
    }
    return cues
}

// MARK: - Player presenter (resume + subtitle overlay)

enum PlayerPresenter {
    static let vlcExtensions: Set<String> = ["mkv", "avi", "wmv", "flv", "ts", "m2ts", "webm"]
    static func play(url: URL, title: String, from presenter: UIViewController,
                     resumeKey: String? = nil, posterURL: String? = nil) {
        let key = resumeKey ?? url.absoluteString
        let ext = url.pathExtension.lowercased()
        #if canImport(VLCKit)
        if vlcExtensions.contains(ext) {
            presenter.present(VLCPlayerViewController(url: url, title: title, resumeKey: key,
                                                      posterURL: posterURL),
                              animated: true)
            return
        }
        #endif
        presenter.present(CinePlayerViewController(url: url, title: title, resumeKey: key,
                                                   posterURL: posterURL),
                          animated: true)
    }
}

// MARK: - Local files & downloads storage

enum FileStore {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    static func folder(_ name: String) -> URL {
        let url = documents.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func files(in name: String) -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folder(name), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return contents.filter { !$0.hasDirectoryPath }
            .sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
    }
    static func sizeText(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
    static let playableExtensions: Set<String> = ["mp4", "mov", "m4v", "m3u8", "mkv", "avi", "wmv", "flv", "ts", "m2ts", "webm"]
}

final class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()
    private var session: URLSession!
    private var names: [Int: String] = [:]
    var progress: [String: Double] = [:]   // filename -> 0...1
    var bytes: [String: (written: Int64, expected: Int64)] = [:]
    private var lastPost: [String: Date] = [:]
    // Pause/resume + speed tracking
    private(set) var pausedNames: Set<String> = []
    private var pausingNames: Set<String> = []
    private var cancellingNames: Set<String> = []
    private var speedSamples: [String: (date: Date, bytes: Int64, mbps: Double)] = [:]
    private var maxWritten: [String: Int64] = [:] // progress never goes backwards
    private(set) var failedNames: Set<String> = []
    private var knownURLs: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "CineFinder.downloadURLs") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "CineFinder.downloadURLs") }
    }
    func taskState(_ name: String) -> String {
        if failedNames.contains(name) { return "Failed — tap Retry" }
        if pausedNames.contains(name) { return "Paused" }
        return "Downloading"
    }
    private let pausedKey = "CineFinder.pausedDownloads" // name -> [url, written, expected]
    var activeNames: [String] {
        Array(Set(progress.keys).union(pausedNames).union(failedNames)).sorted()
    }
    func isPaused(_ name: String) -> Bool { pausedNames.contains(name) }
    private func resumeDataURL(_ name: String) -> URL {
        FileStore.folder("ResumeData").appendingPathComponent(name + ".resume")
    }
    private func persistPaused() {
        var dict: [String: [String]] = [:]
        let old = UserDefaults.standard.dictionary(forKey: pausedKey) as? [String: [String]] ?? [:]
        for name in pausedNames { if let v = old[name] { dict[name] = v } }
        UserDefaults.standard.set(dict, forKey: pausedKey)
    }
    private func savePausedMeta(name: String, url: String) {
        var dict = UserDefaults.standard.dictionary(forKey: pausedKey) as? [String: [String]] ?? [:]
        let b = bytes[name]
        dict[name] = [url, String(b?.written ?? 0), String(b?.expected ?? -1)]
        UserDefaults.standard.set(dict, forKey: pausedKey)
    }
    func retry(name: String) {
        failedNames.remove(name)
        // Prefer resume data if any, else restart from known URL.
        if FileManager.default.fileExists(atPath: resumeDataURL(name).path) {
            pausedNames.insert(name); resume(name: name); return
        }
        guard let urlString = knownURLs[name], let url = URL(string: urlString) else {
            lastError = "Could not retry \(name): original URL not saved."
            failedNames.insert(name)
            NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
            return
        }
        progress[name] = nil; bytes[name] = nil; maxWritten[name] = nil
        start(url: url, name: name)
    }
    func cancel(name: String) {
        cancellingNames.insert(name)
        pausedNames.remove(name)
        try? FileManager.default.removeItem(at: resumeDataURL(name))
        var dict = UserDefaults.standard.dictionary(forKey: pausedKey) as? [String: [String]] ?? [:]
        dict[name] = nil; UserDefaults.standard.set(dict, forKey: pausedKey)
        progress[name] = nil; bytes[name] = nil; speedSamples[name] = nil; lastPost[name] = nil; maxWritten[name] = nil; failedNames.remove(name)
        session.getAllTasks { tasks in
            for task in tasks where task.taskDescription == name { task.cancel() }
        }
        NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
    }
    func pause(name: String) {
        pausingNames.insert(name)
        session.getAllTasks { [weak self] tasks in
            guard let self = self else { return }
            for task in tasks where task.taskDescription == name {
                guard let dl = task as? URLSessionDownloadTask else { continue }
                let urlString = dl.originalRequest?.url?.absoluteString ?? ""
                dl.cancel(byProducingResumeData: { [weak self] data in
                    guard let self = self else { return }
                    DispatchQueue.main.async {
                        if let data = data {
                            try? data.write(to: self.resumeDataURL(name), options: .atomic)
                        }
                        self.savePausedMeta(name: name, url: urlString)
                        self.pausedNames.insert(name)
                        self.speedSamples[name] = nil
                        NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
                    }
                })
            }
        }
    }
    func resume(name: String) {
        pausedNames.remove(name)
        let dict = UserDefaults.standard.dictionary(forKey: pausedKey) as? [String: [String]] ?? [:]
        let urlString = dict[name]?.first ?? ""
        var task: URLSessionDownloadTask?
        if let data = try? Data(contentsOf: resumeDataURL(name)), !data.isEmpty {
            task = session.downloadTask(withResumeData: data)
        } else if let url = URL(string: urlString) {
            task = session.downloadTask(with: url) // no resume data: restart
        }
        guard let task = task else {
            lastError = "Could not resume \(name): no resume data or URL saved."
            pausedNames.insert(name)
            NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
            return
        }
        task.taskDescription = name
        names[task.taskIdentifier] = name
        persistNames()
        if progress[name] == nil { progress[name] = 0 }
        task.resume()
        NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
    }
    func speedText(_ name: String) -> String {
        if pausedNames.contains(name) { return "Paused" }
        guard let sample = speedSamples[name], sample.mbps > 0.01 else { return "" }
        var text = String(format: "%.1f MB/s", sample.mbps)
        if let b = bytes[name], b.expected > b.written {
            let eta = Double(b.expected - b.written) / (sample.mbps * 1_000_000)
            if eta.isFinite {
                let m = Int(eta) / 60, sec = Int(eta) % 60
                text += m > 0 ? " · ~\(m)m \(sec)s left" : " · ~\(sec)s left"
            }
        }
        return text
    }
    func progressText(_ name: String) -> String {
        let fmt = ByteCountFormatter(); fmt.countStyle = .file
        if let b = bytes[name], b.expected > 0 {
            let pct = Int(Double(b.written) / Double(b.expected) * 100)
            let sp = speedText(name)
            return "Downloading… \(pct)% · \(fmt.string(fromByteCount: b.written)) of \(fmt.string(fromByteCount: b.expected))" + (sp.isEmpty ? "" : " · \(sp)")
        }
        if let b = bytes[name], b.written > 0 {
            let sp = speedText(name)
            return "Downloading… \(fmt.string(fromByteCount: b.written)) so far" + (sp.isEmpty ? "" : " · \(sp)")
        }
        if failedNames.contains(name) {
            if let b = bytes[name], b.expected > 0 {
                let pct = Int(Double(b.written) / Double(b.expected) * 100)
                return "Failed at \(pct)% · tap Retry"
            }
            return "Failed · tap Retry"
        }
        if pausedNames.contains(name) {
            if let b = bytes[name], b.expected > 0 {
                let pct = Int(Double(b.written) / Double(b.expected) * 100)
                return "Paused · \(pct)% · \(fmt.string(fromByteCount: b.written)) of \(fmt.string(fromByteCount: b.expected))"
            }
            return "Paused"
        }
        return "Downloading…"
    }
    var backgroundCompletionHandler: (() -> Void)?
    /// Last download failure, shown in Downloads tab instead of vanishing silently.
    var lastError: String? {
        get { UserDefaults.standard.string(forKey: "CineFinder.downloadError") }
        set { UserDefaults.standard.set(newValue, forKey: "CineFinder.downloadError") }
    }
    private let namesKey = "CineFinder.downloadNames"
    static func errorDetail(_ error: Error) -> String {
        let ns = error as NSError
        var text = "\(ns.localizedDescription) [\(ns.domain) \(ns.code)]"
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " Underlying: \(underlying.localizedDescription) [\(underlying.domain) \(underlying.code)]"
        }
        return text
    }
    static func freeBytes() -> Int64? {
        let values = try? FileStore.documents.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
    static func freeText() -> String {
        guard let free = freeBytes() else { return "unknown" }
        return ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
    }
    /// Move stray video files (Documents root / Local) into Downloads so
    /// finished downloads from earlier bugs reappear in the tab.
    func recoverOrphans() {
        let fm = FileManager.default
        let downloads = FileStore.folder("Downloads")
        for dir in [FileStore.documents] {
            let items = (try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey])) ?? []
            for item in items {
                let values = try? item.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
                guard values?.isDirectory != true,
                      FileStore.playableExtensions.contains(item.pathExtension.lowercased()),
                      (values?.fileSize ?? 0) > 1_000_000 else { continue }
                if dir == FileStore.documents,
                   ["Downloads", "Local", "Playlists"].contains(item.lastPathComponent) { continue }
                var dest = downloads.appendingPathComponent(item.lastPathComponent)
                if fm.fileExists(atPath: dest.path) {
                    let base = (item.lastPathComponent as NSString).deletingPathExtension
                    let ext = item.pathExtension
                    var n = 2
                    repeat {
                        dest = downloads.appendingPathComponent("\(base) (\(n)).\(ext)")
                        n += 1
                    } while fm.fileExists(atPath: dest.path)
                }
                if (try? fm.moveItem(at: item, to: dest)) != nil {
                    NSLog("CineFinder recovered orphan download: %@", dest.path)
                }
            }
        }
        NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
    }
    private func persistNames() {
        UserDefaults.standard.set(
            Dictionary(uniqueKeysWithValues: names.map { (String($0.key), $0.value) }),
            forKey: namesKey)
    }
    private override init() {
        super.init()
        let config = URLSessionConfiguration.background(
            withIdentifier: "com.libane25.cinefinder.downloads")
        config.sessionSendsLaunchEvents = true
        // NOTE: background sessions can be throttled by iOS when the app is
        // suspended; that is the trade-off for downloads finishing in the
        // background. Foreground we remove every discretionary limit we can.
        config.isDiscretionary = false
        config.allowsCellularAccess = true
        config.allowsExpensiveNetworkAccess = true
        config.allowsConstrainedNetworkAccess = true
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 7 * 24 * 3600
        if #available(iOS 15.0, *) { config.multipathServiceType = .handover }
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        if let saved = UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] {
            for (k, v) in saved { if let id = Int(k) { names[id] = v } }
        }
        if let paused = UserDefaults.standard.dictionary(forKey: pausedKey) as? [String: [String]] {
            for (name, meta) in paused {
                pausedNames.insert(name)
                let written = meta.count > 1 ? Int64(meta[1]) ?? 0 : 0
                let expected = meta.count > 2 ? Int64(meta[2]) ?? -1 : -1
                bytes[name] = (written, expected)
                if expected > 0 { progress[name] = Double(written) / Double(expected) }
            }
        }
        // Reconnect to downloads that kept running while app was away/killed.
        session.getAllTasks { [weak self] tasks in
            guard let self = self else { return }
            DispatchQueue.main.async {
                for task in tasks {
                    guard let dl = task as? URLSessionDownloadTask else { continue }
                    let name = self.names[dl.taskIdentifier]
                        ?? dl.originalRequest?.url?.lastPathComponent
                        ?? "Download \(dl.taskIdentifier)"
                    self.names[dl.taskIdentifier] = name
                    // Preserve real counts; never reset progress to 0.
                    let received = max(dl.countOfBytesReceived, self.maxWritten[name] ?? 0)
                    self.maxWritten[name] = received
                    let expected = dl.countOfBytesExpectedToReceive
                    self.bytes[name] = (received, expected)
                    if expected > 0 {
                        self.progress[name] = max(self.progress[name] ?? 0,
                                                  Double(received) / Double(expected))
                    } else if self.progress[name] == nil {
                        self.progress[name] = 0
                    }
                    if let u = dl.originalRequest?.url?.absoluteString {
                        var urls = self.knownURLs; urls[name] = u; self.knownURLs = urls
                    }
                }
                self.persistNames()
                NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
            }
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in self?.recoverOrphans() }
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async { [weak self] in
            self?.backgroundCompletionHandler?()
            self?.backgroundCompletionHandler = nil
        }
    }
    func start(url: URL, name: String) {
        var fileName = name
            .replacingOccurrences(of: "[/:\\?%*|\"<>]", with: "-",
                                  options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if fileName.isEmpty { fileName = "Download" }
        let knownExts: Set<String> = ["mp4","mov","m4v","mkv","avi","wmv","flv","ts","m2ts","webm"]
        if !knownExts.contains((fileName as NSString).pathExtension.lowercased()) {
            let ext = knownExts.contains(url.pathExtension.lowercased())
                ? url.pathExtension.lowercased() : "mp4"
            fileName += ".\(ext)"
        }
        // Dedupe: never start a second task for same file/URL — that was
        // resetting progress to 0 and restarting downloads from scratch.
        if pausedNames.contains(fileName) {
            resume(name: fileName)
            NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
            return
        }
        if progress[fileName] != nil || failedNames.contains(fileName) {
            // Already active (or failed awaiting Retry): show existing.
            NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
            return
        }
        var urls = knownURLs; urls[fileName] = url.absoluteString; knownURLs = urls
        lastError = nil
        if let free = Self.freeBytes(), free < 200_000_000 {
            lastError = "Low storage: only \(Self.freeText()) free. \(fileName) may not save. Free up space, then retry."
        }
        progress[fileName] = 0
        bytes[fileName] = (0, -1)
        let task = session.downloadTask(with: url)
        // taskDescription survives app relaunch with the background task,
        // unlike our in-memory/persisted identifier mapping.
        task.taskDescription = fileName
        names[task.taskIdentifier] = fileName
        persistNames()
        task.resume()
        NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let name = names[downloadTask.taskIdentifier] else { return }
        if totalBytesExpectedToWrite > 0, let free = Self.freeBytes(),
           totalBytesExpectedToWrite - totalBytesWritten > free {
            lastError = "Not enough space for \(name): needs \(ByteCountFormatter.string(fromByteCount: totalBytesExpectedToWrite, countStyle: .file)), only \(Self.freeText()) free."
        }
        let now = Date()
        if let last = lastPost[name], now.timeIntervalSince(last) < 1.0,
           totalBytesExpectedToWrite <= 0 || totalBytesWritten < totalBytesExpectedToWrite {
            // Record bytes only; table reloads throttled to 1/sec so UI
            // work never competes with the download itself.
            DispatchQueue.main.async { let w = max(totalBytesWritten, self.maxWritten[name] ?? 0); self.maxWritten[name] = w; self.bytes[name] = (w, totalBytesExpectedToWrite) }
            return
        }
        lastPost[name] = now
        DispatchQueue.main.async {
            if let prev = self.speedSamples[name] {
                let dt = now.timeIntervalSince(prev.date)
                if dt > 0.2 {
                    let inst = Double(max(0, totalBytesWritten - prev.bytes)) / dt / 1_000_000
                    let smoothed = prev.mbps > 0 ? prev.mbps * 0.6 + inst * 0.4 : inst
                    self.speedSamples[name] = (now, totalBytesWritten, smoothed)
                }
            } else {
                self.speedSamples[name] = (now, totalBytesWritten, 0)
            }
            let written = max(totalBytesWritten, self.maxWritten[name] ?? 0)
            self.maxWritten[name] = written
            self.bytes[name] = (written, totalBytesExpectedToWrite)
            if totalBytesExpectedToWrite > 0 {
                self.progress[name] = max(self.progress[name] ?? 0,
                                          Double(written) / Double(totalBytesExpectedToWrite))
            }
            NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // NEVER bail out here: the temp file is deleted when this returns.
        let name = names[downloadTask.taskIdentifier]
            ?? downloadTask.taskDescription
            ?? downloadTask.response?.suggestedFilename
            ?? downloadTask.originalRequest?.url?.lastPathComponent
            ?? "Download \(downloadTask.taskIdentifier).mp4"
        names[downloadTask.taskIdentifier] = nil; persistNames()
        let fm = FileManager.default
        let tempSize = (try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard fm.fileExists(atPath: location.path), tempSize > 0 else {
            lastError = "Could not save \(name): downloaded temp file missing or empty (\(tempSize) bytes) at \(location.path). Free space: \(Self.freeText())."
            DispatchQueue.main.async {
                self.progress[name] = nil; self.bytes[name] = nil; self.lastPost[name] = nil; self.speedSamples[name] = nil; self.pausedNames.remove(name)
                NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
            }
            return
        }
        func uniqueDest(in folder: URL) -> URL {
            var dest = folder.appendingPathComponent(name)
            if fm.fileExists(atPath: dest.path) {
                let base = (name as NSString).deletingPathExtension
                let ext = (name as NSString).pathExtension
                var n = 2
                repeat {
                    dest = folder.appendingPathComponent(
                        ext.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(ext)")
                    n += 1
                } while fm.fileExists(atPath: dest.path)
            }
            return dest
        }
        let downloads = FileStore.folder("Downloads")
        try? fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        let writable = fm.isWritableFile(atPath: downloads.path)
        var errors: [String] = []
        var saved: URL?
        // Attempts: move to Downloads, copy to Downloads, move/copy to
        // Documents root, copy via tmp staging then Documents.
        let attempts: [(String, () throws -> URL)] = [
            ("move→Downloads", { let d = uniqueDest(in: downloads); try fm.moveItem(at: location, to: d); return d }),
            ("copy→Downloads", { let d = uniqueDest(in: downloads); try fm.copyItem(at: location, to: d); return d }),
            ("move→Documents", { let d = uniqueDest(in: FileStore.documents); try fm.moveItem(at: location, to: d); return d }),
            ("copy→Documents", { let d = uniqueDest(in: FileStore.documents); try fm.copyItem(at: location, to: d); return d }),
            ("tmp→Documents", {
                let staged = fm.temporaryDirectory.appendingPathComponent(name)
                try? fm.removeItem(at: staged)
                try fm.copyItem(at: location, to: staged)
                let d = uniqueDest(in: downloads)
                try fm.moveItem(at: staged, to: d)
                return d
            })
        ]
        for (label, attempt) in attempts {
            if saved != nil { break }
            // Source may have been moved by a partially-successful attempt.
            guard fm.fileExists(atPath: location.path) || label.hasPrefix("tmp") else { continue }
            do { saved = try attempt() }
            catch { errors.append("\(label): \(Self.errorDetail(error))") }
        }
        if let saved = saved {
            try? fm.setAttributes([.protectionKey: FileProtectionType.none],
                                  ofItemAtPath: saved.path)
            NSLog("CineFinder download saved: %@ (%lld bytes)", saved.path, Int64(tempSize))
            if saved.deletingLastPathComponent() != downloads {
                recoverOrphans()
            }
        } else {
            lastError = "Could not save \(name) (\(ByteCountFormatter.string(fromByteCount: Int64(tempSize), countStyle: .file))). Downloads writable: \(writable). Free space: \(Self.freeText()). Attempts: " + errors.joined(separator: " | ")
        }
        DispatchQueue.main.async {
            self.progress[name] = nil; self.bytes[name] = nil; self.lastPost[name] = nil; self.speedSamples[name] = nil; self.pausedNames.remove(name)
            NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let error = error else { return }
        let name = names[task.taskIdentifier] ?? task.taskDescription ?? "Download"
        names[task.taskIdentifier] = nil; persistNames()
        let wasPausing = pausingNames.remove(name) != nil
        let wasCancelling = cancellingNames.remove(name) != nil
        if (error as NSError).code != NSURLErrorCancelled, !wasPausing, !wasCancelling {
            lastError = "\(name) failed: \(Self.errorDetail(error)) Free space: \(Self.freeText())."
        }
        DispatchQueue.main.async {
            if wasCancelling {
                self.progress[name] = nil; self.bytes[name] = nil; self.maxWritten[name] = nil
            } else if !wasPausing {
                // No automatic restart: keep progress, show Retry button.
                self.failedNames.insert(name)
                if self.progress[name] == nil { self.progress[name] = 0 }
            }
            self.lastPost[name] = nil; self.speedSamples[name] = nil
            NotificationCenter.default.post(name: .cineDownloadsChanged, object: nil)
        }
    }
}

extension Notification.Name {
    static let cineDownloadsChanged = Notification.Name("CineFinder.downloadsChanged")
}

// MARK: - M3U playlists / Live TV

struct Channel: Codable, Equatable {
    let name: String
    let url: String
    let logo: String?
    let group: String?
    var tvgId: String? = nil
}

struct Playlist: Codable, Equatable {
    let id: String
    var name: String
    var sourceURL: String?
    var channels: [Channel]
    var epgURL: String? = nil
}

final class PlaylistStore {
    static let shared = PlaylistStore()
    private var fileURL: URL { FileStore.folder("Playlists").appendingPathComponent("playlists.json") }
    var playlists: [Playlist] {
        get {
            guard let data = try? Data(contentsOf: fileURL),
                  let v = try? JSONDecoder().decode([Playlist].self, from: data) else { return [] }
            return v
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }
    func add(_ p: Playlist) { playlists = playlists.filter { $0.id != p.id } + [p] }
    func remove(id: String) { playlists = playlists.filter { $0.id != id } }
}

func parseM3U(_ content: String) -> [Channel] {
    var channels: [Channel] = []
    var pendingName: String?
    var pendingLogo: String?
    var pendingGroup: String?
    var pendingTvgId: String?
    func attr(_ key: String, in line: String) -> String? {
        guard let r = line.range(of: "\(key)=\"") else { return nil }
        let rest = line[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let v = String(rest[..<end])
        return v.isEmpty ? nil : v
    }
    for rawLine in content.components(separatedBy: .newlines) {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("#EXTINF") {
            pendingLogo = attr("tvg-logo", in: line)
            pendingGroup = attr("group-title", in: line)
            pendingTvgId = attr("tvg-id", in: line)
            if let comma = line.lastIndex(of: ",") {
                pendingName = String(line[line.index(after: comma)...])
                    .trimmingCharacters(in: .whitespaces)
            } else {
                pendingName = attr("tvg-name", in: line)
            }
        } else if !line.isEmpty, !line.hasPrefix("#") {
            let name = (pendingName?.isEmpty == false) ? pendingName! : line
            channels.append(Channel(name: name, url: line, logo: pendingLogo,
                                    group: pendingGroup, tvgId: pendingTvgId))
            pendingName = nil; pendingLogo = nil; pendingGroup = nil; pendingTvgId = nil
            if channels.count >= 20000 { break }
        }
    }
    return channels
}

final class LiveViewController: UITableViewController, UIDocumentPickerDelegate {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .add, target: self, action: #selector(addTapped))
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated); tableView.reloadData()
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        max(PlaylistStore.shared.playlists.count, 1)
    }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: "cell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        cell.backgroundColor = Theme.background
        let list = PlaylistStore.shared.playlists
        if list.isEmpty {
            cell.textLabel?.text = "No playlists yet. Tap + to add your own M3U playlist URL or file."
            cell.textLabel?.numberOfLines = 0
            cell.textLabel?.textColor = Theme.secondary
            cell.detailTextLabel?.text = nil
            cell.accessoryType = .none
        } else {
            let p = list[ip.row]
            cell.textLabel?.text = p.name
            cell.textLabel?.textColor = .white
            cell.detailTextLabel?.text = "\(p.channels.count) channels"
            cell.detailTextLabel?.textColor = Theme.secondary
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }
    private func downloadControls(name: String) -> UIView {
        let paused = DownloadManager.shared.isPaused(name)
        let failed = DownloadManager.shared.failedNames.contains(name)
        let pauseBtn = UIButton(type: .system)
        pauseBtn.setImage(UIImage(systemName: failed ? "arrow.clockwise.circle.fill" : (paused ? "play.circle.fill" : "pause.circle.fill"),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        pauseBtn.tintColor = Theme.accent
        pauseBtn.accessibilityLabel = failed ? "Retry download" : (paused ? "Resume download" : "Pause download")
        pauseBtn.addAction(UIAction { _ in
            if failed { DownloadManager.shared.retry(name: name) }
            else if paused { DownloadManager.shared.resume(name: name) }
            else { DownloadManager.shared.pause(name: name) }
        }, for: .touchUpInside)
        let cancelBtn = UIButton(type: .system)
        cancelBtn.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        cancelBtn.tintColor = .systemRed
        cancelBtn.accessibilityLabel = "Cancel download"
        cancelBtn.addAction(UIAction { [weak self] _ in self?.confirmCancel(name: name) },
                            for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [pauseBtn, cancelBtn])
        stack.axis = .horizontal; stack.spacing = 14
        stack.frame = CGRect(x: 0, y: 0, width: 84, height: 44)
        return stack
    }
    private func confirmCancel(name: String) {
        let a = UIAlertController(title: "Cancel download?",
            message: "\(name) will stop and its partial data will be removed.",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel Download", style: .destructive) { _ in
            DownloadManager.shared.cancel(name: name)
        })
        a.addAction(UIAlertAction(title: "Keep Downloading", style: .cancel))
        present(a, animated: true)
    }
    override func tableView(_ t: UITableView,
                            trailingSwipeActionsConfigurationForRowAt ip: IndexPath)
        -> UISwipeActionsConfiguration? {
        if Section(rawValue: ip.section) == .active, ip.row < active.count {
            let name = active[ip.row]
            let paused = DownloadManager.shared.isPaused(name)
            let pause = UIContextualAction(style: .normal,
                                           title: paused ? "Resume" : "Pause") { _, _, done in
                if paused { DownloadManager.shared.resume(name: name) }
                else { DownloadManager.shared.pause(name: name) }
                done(true)
            }
            pause.backgroundColor = Theme.accent
            let cancel = UIContextualAction(style: .destructive, title: "Cancel") {
                [weak self] _, _, done in
                self?.confirmCancel(name: name); done(true)
            }
            return UISwipeActionsConfiguration(actions: [cancel, pause])
        }
        if Section(rawValue: ip.section) == .completed, ip.row < files.count {
            let file = files[ip.row]
            let delete = UIContextualAction(style: .destructive, title: "Delete") {
                [weak self] _, _, done in
                try? FileManager.default.removeItem(at: file)
                self?.tableView.reloadData(); done(true)
            }
            return UISwipeActionsConfiguration(actions: [delete])
        }
        return nil
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        let list = PlaylistStore.shared.playlists
        guard ip.row < list.count else { return }
        navigationController?.pushViewController(
            ChannelListViewController(playlist: list[ip.row]), animated: true)
    }
    override func tableView(_ t: UITableView,
                            commit style: UITableViewCell.EditingStyle, forRowAt ip: IndexPath) {
        let list = PlaylistStore.shared.playlists
        guard style == .delete, ip.row < list.count else { return }
        PlaylistStore.shared.remove(id: list[ip.row].id)
        t.reloadData()
    }
    @objc private func addTapped() {
        let sheet = UIAlertController(title: "Add M3U Playlist", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "From URL", style: .default) { [weak self] _ in
            self?.addFromURL()
        })
        sheet.addAction(UIAlertAction(title: "Import .m3u File", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let types: [UTType] = [UTType(filenameExtension: "m3u") ?? .text,
                                   UTType(filenameExtension: "m3u8") ?? .text, .text]
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
            picker.delegate = self
            self.present(picker, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(sheet, animated: true)
    }
    private func addFromURL() {
        let alert = UIAlertController(title: "Playlist URL",
            message: "Paste the M3U playlist URL you are authorized to use.", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Name (optional)" }
        alert.addTextField {
            $0.placeholder = "https://…/playlist.m3u"
            $0.keyboardType = .URL; $0.autocapitalizationType = .none
        }
        alert.addTextField {
            $0.placeholder = "EPG XMLTV URL (optional)"
            $0.keyboardType = .URL; $0.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Add", style: .default) { [weak self] _ in
            guard let self = self,
                  let text = alert.textFields?[1].text?.trimmingCharacters(in: .whitespaces),
                  let url = URL(string: text) else { return }
            let name = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces)
            let epg = (alert.textFields?.count ?? 0) > 2
                ? alert.textFields?[2].text?.trimmingCharacters(in: .whitespaces) : nil
            self.fetchPlaylist(url: url,
                               name: (name?.isEmpty == false) ? name! : (url.host ?? "Playlist"),
                               epgURL: (epg?.isEmpty == false) ? epg : nil)
        })
        present(alert, animated: true)
    }
    private func fetchPlaylist(url: URL, name: String, epgURL: String? = nil) {
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.center = view.center; spinner.startAnimating(); view.addSubview(spinner)
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            DispatchQueue.global(qos: .userInitiated).async {
                let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let channels = parseM3U(text)
                DispatchQueue.main.async {
                    spinner.removeFromSuperview()
                    guard let self = self else { return }
                    if channels.isEmpty {
                        self.showAlert("No channels found in that playlist.")
                    } else {
                        PlaylistStore.shared.add(Playlist(
                            id: UUID().uuidString, name: name,
                            sourceURL: url.absoluteString, channels: channels,
                            epgURL: epgURL))
                        self.tableView.reloadData()
                    }
                }
            }
        }.resume()
    }
    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let channels = parseM3U(text)
            DispatchQueue.main.async {
                if channels.isEmpty {
                    self.showAlert("No channels found in that file.")
                } else {
                    PlaylistStore.shared.add(Playlist(
                        id: UUID().uuidString,
                        name: url.deletingPathExtension().lastPathComponent,
                        sourceURL: nil, channels: channels))
                    self.tableView.reloadData()
                }
            }
        }
    }
    func showAlert(_ message: String) {
        let a = UIAlertController(title: "CineFinder", message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }
}

final class ChannelListViewController: UITableViewController, UISearchResultsUpdating {
    private let playlist: Playlist
    private var filtered: [Channel]
    init(playlist: Playlist) {
        self.playlist = playlist
        self.filtered = playlist.channels
        super.init(style: .plain)
        title = playlist.name
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search \(playlist.channels.count) channels"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Guide", style: .plain, target: self, action: #selector(guideTapped))
        if playlist.epgURL != nil,
           EPGStore.shared.programmes(playlistID: playlist.id).isEmpty {
            EPGStore.shared.fetch(playlist: playlist) { [weak self] _ in
                self?.tableView.reloadData()
            }
        }
    }
    @objc private func guideTapped() {
        navigationController?.pushViewController(
            GuideViewController(playlist: playlist), animated: true)
    }
    func updateSearchResults(for searchController: UISearchController) {
        let q = (searchController.searchBar.text ?? "").lowercased()
        filtered = q.isEmpty ? playlist.channels : playlist.channels.filter {
            $0.name.lowercased().contains(q) || ($0.group ?? "").lowercased().contains(q)
        }
        tableView.reloadData()
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { filtered.count }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: "cell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        cell.backgroundColor = Theme.background
        let ch = filtered[ip.row]
        cell.textLabel?.text = ch.name
        cell.textLabel?.textColor = .white
        let guide = EPGStore.shared.nowNext(playlistID: playlist.id, channel: ch)
        if let now = guide.now {
            cell.detailTextLabel?.text = "▶ \(now.title)"
                + (guide.next.map { "  ·  Next: \($0.title)" } ?? "")
        } else {
            cell.detailTextLabel?.text = ch.group
        }
        cell.detailTextLabel?.textColor = Theme.secondary
        cell.imageView?.image = UIImage(systemName: "tv")
        cell.imageView?.tintColor = Theme.accent
        if let logo = ch.logo, let url = URL(string: logo) {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let data = data, let img = UIImage(data: data) else { return }
                DispatchQueue.main.async {
                    if cell.textLabel?.text == ch.name { cell.imageView?.image = img }
                }
            }.resume()
        }
        return cell
    }
    private func downloadControls(name: String) -> UIView {
        let paused = DownloadManager.shared.isPaused(name)
        let failed = DownloadManager.shared.failedNames.contains(name)
        let pauseBtn = UIButton(type: .system)
        pauseBtn.setImage(UIImage(systemName: failed ? "arrow.clockwise.circle.fill" : (paused ? "play.circle.fill" : "pause.circle.fill"),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        pauseBtn.tintColor = Theme.accent
        pauseBtn.accessibilityLabel = failed ? "Retry download" : (paused ? "Resume download" : "Pause download")
        pauseBtn.addAction(UIAction { _ in
            if failed { DownloadManager.shared.retry(name: name) }
            else if paused { DownloadManager.shared.resume(name: name) }
            else { DownloadManager.shared.pause(name: name) }
        }, for: .touchUpInside)
        let cancelBtn = UIButton(type: .system)
        cancelBtn.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        cancelBtn.tintColor = .systemRed
        cancelBtn.accessibilityLabel = "Cancel download"
        cancelBtn.addAction(UIAction { [weak self] _ in self?.confirmCancel(name: name) },
                            for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [pauseBtn, cancelBtn])
        stack.axis = .horizontal; stack.spacing = 14
        stack.frame = CGRect(x: 0, y: 0, width: 84, height: 44)
        return stack
    }
    private func confirmCancel(name: String) {
        let a = UIAlertController(title: "Cancel download?",
            message: "\(name) will stop and its partial data will be removed.",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel Download", style: .destructive) { _ in
            DownloadManager.shared.cancel(name: name)
        })
        a.addAction(UIAlertAction(title: "Keep Downloading", style: .cancel))
        present(a, animated: true)
    }
    override func tableView(_ t: UITableView,
                            trailingSwipeActionsConfigurationForRowAt ip: IndexPath)
        -> UISwipeActionsConfiguration? {
        if Section(rawValue: ip.section) == .active, ip.row < active.count {
            let name = active[ip.row]
            let paused = DownloadManager.shared.isPaused(name)
            let pause = UIContextualAction(style: .normal,
                                           title: paused ? "Resume" : "Pause") { _, _, done in
                if paused { DownloadManager.shared.resume(name: name) }
                else { DownloadManager.shared.pause(name: name) }
                done(true)
            }
            pause.backgroundColor = Theme.accent
            let cancel = UIContextualAction(style: .destructive, title: "Cancel") {
                [weak self] _, _, done in
                self?.confirmCancel(name: name); done(true)
            }
            return UISwipeActionsConfiguration(actions: [cancel, pause])
        }
        if Section(rawValue: ip.section) == .completed, ip.row < files.count {
            let file = files[ip.row]
            let delete = UIContextualAction(style: .destructive, title: "Delete") {
                [weak self] _, _, done in
                try? FileManager.default.removeItem(at: file)
                self?.tableView.reloadData(); done(true)
            }
            return UISwipeActionsConfiguration(actions: [delete])
        }
        return nil
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        let ch = filtered[ip.row]
        guard let url = URL(string: ch.url) else { return }
        PlayerPresenter.play(url: url, title: ch.name, from: self, resumeKey: "live:\(ch.url)")
    }
}

// MARK: - Generic remote list (Jellyfin / Plex / Trakt)

struct RemoteItem {
    let title: String
    let subtitle: String?
    let posterURL: String?
    let streamURL: URL?
    let mediaItem: MediaItem?
}

final class RemoteListViewController: UITableViewController {
    private var items: [RemoteItem] = []
    private let loader: (@escaping ([RemoteItem]) -> Void) -> Void
    init(title: String, loader: @escaping (@escaping ([RemoteItem]) -> Void) -> Void) {
        self.loader = loader
        super.init(style: .plain)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.center = view.center; spinner.startAnimating(); view.addSubview(spinner)
        loader { [weak self] result in
            spinner.removeFromSuperview()
            self?.items = result
            self?.tableView.reloadData()
        }
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        max(items.count, 1)
    }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: "cell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        cell.backgroundColor = Theme.background
        if items.isEmpty {
            cell.textLabel?.text = "Nothing found. Check server settings in Library → Settings."
            cell.textLabel?.numberOfLines = 0
            cell.textLabel?.textColor = Theme.secondary
            cell.detailTextLabel?.text = nil
        } else {
            let item = items[ip.row]
            cell.textLabel?.text = item.title
            cell.textLabel?.textColor = .white
            cell.detailTextLabel?.text = item.subtitle
            cell.detailTextLabel?.textColor = Theme.secondary
            cell.accessoryType = .disclosureIndicator
            cell.imageView?.image = UIImage(systemName: "film")
            cell.imageView?.tintColor = Theme.accent
            if let poster = item.posterURL, let url = URL(string: poster) {
                URLSession.shared.dataTask(with: url) { data, _, _ in
                    guard let data = data, let img = UIImage(data: data) else { return }
                    DispatchQueue.main.async {
                        if cell.textLabel?.text == item.title { cell.imageView?.image = img }
                    }
                }.resume()
            }
        }
        return cell
    }
    private func downloadControls(name: String) -> UIView {
        let paused = DownloadManager.shared.isPaused(name)
        let failed = DownloadManager.shared.failedNames.contains(name)
        let pauseBtn = UIButton(type: .system)
        pauseBtn.setImage(UIImage(systemName: failed ? "arrow.clockwise.circle.fill" : (paused ? "play.circle.fill" : "pause.circle.fill"),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        pauseBtn.tintColor = Theme.accent
        pauseBtn.accessibilityLabel = failed ? "Retry download" : (paused ? "Resume download" : "Pause download")
        pauseBtn.addAction(UIAction { _ in
            if failed { DownloadManager.shared.retry(name: name) }
            else if paused { DownloadManager.shared.resume(name: name) }
            else { DownloadManager.shared.pause(name: name) }
        }, for: .touchUpInside)
        let cancelBtn = UIButton(type: .system)
        cancelBtn.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        cancelBtn.tintColor = .systemRed
        cancelBtn.accessibilityLabel = "Cancel download"
        cancelBtn.addAction(UIAction { [weak self] _ in self?.confirmCancel(name: name) },
                            for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [pauseBtn, cancelBtn])
        stack.axis = .horizontal; stack.spacing = 14
        stack.frame = CGRect(x: 0, y: 0, width: 84, height: 44)
        return stack
    }
    private func confirmCancel(name: String) {
        let a = UIAlertController(title: "Cancel download?",
            message: "\(name) will stop and its partial data will be removed.",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel Download", style: .destructive) { _ in
            DownloadManager.shared.cancel(name: name)
        })
        a.addAction(UIAlertAction(title: "Keep Downloading", style: .cancel))
        present(a, animated: true)
    }
    override func tableView(_ t: UITableView,
                            trailingSwipeActionsConfigurationForRowAt ip: IndexPath)
        -> UISwipeActionsConfiguration? {
        if Section(rawValue: ip.section) == .active, ip.row < active.count {
            let name = active[ip.row]
            let paused = DownloadManager.shared.isPaused(name)
            let pause = UIContextualAction(style: .normal,
                                           title: paused ? "Resume" : "Pause") { _, _, done in
                if paused { DownloadManager.shared.resume(name: name) }
                else { DownloadManager.shared.pause(name: name) }
                done(true)
            }
            pause.backgroundColor = Theme.accent
            let cancel = UIContextualAction(style: .destructive, title: "Cancel") {
                [weak self] _, _, done in
                self?.confirmCancel(name: name); done(true)
            }
            return UISwipeActionsConfiguration(actions: [cancel, pause])
        }
        if Section(rawValue: ip.section) == .completed, ip.row < files.count {
            let file = files[ip.row]
            let delete = UIContextualAction(style: .destructive, title: "Delete") {
                [weak self] _, _, done in
                try? FileManager.default.removeItem(at: file)
                self?.tableView.reloadData(); done(true)
            }
            return UISwipeActionsConfiguration(actions: [delete])
        }
        return nil
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        guard ip.row < items.count else { return }
        let item = items[ip.row]
        if let url = item.streamURL {
            PlayerPresenter.play(url: url, title: item.title, from: self)
        } else if let media = item.mediaItem {
            navigationController?.pushViewController(DetailViewController(item: media), animated: true)
        }
    }
}

// MARK: - Server settings + clients (Jellyfin / Plex / Trakt)

enum ServerSettings {
    static func get(_ key: String) -> String {
        UserDefaults.standard.string(forKey: "CineFinder.\(key)") ?? ""
    }
    static func set(_ key: String, _ value: String) {
        UserDefaults.standard.set(value, forKey: "CineFinder.\(key)")
    }
    static func base(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

func fetchJSON(_ request: URLRequest, completion: @escaping (Any?) -> Void) {
    URLSession.shared.dataTask(with: request) { data, _, _ in
        let obj = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        DispatchQueue.main.async { completion(obj) }
    }.resume()
}

enum JellyfinClient {
    static func load(completion: @escaping ([RemoteItem]) -> Void) {
        let base = ServerSettings.base(ServerSettings.get("jellyfinURL"))
        let key = ServerSettings.get("jellyfinKey")
        guard !base.isEmpty, !key.isEmpty,
              let url = URL(string: "\(base)/Items?Recursive=true&IncludeItemTypes=Movie,Episode&SortBy=SortName&Fields=ProductionYear,CommunityRating&api_key=\(key)")
        else { completion([]); return }
        var req = URLRequest(url: url)
        req.setValue(key, forHTTPHeaderField: "X-Emby-Token")
        fetchJSON(req) { obj in
            let items = (obj as? [String: Any])?["Items"] as? [[String: Any]] ?? []
            completion(items.compactMap { item in
                guard let id = item["Id"] as? String,
                      let name = item["Name"] as? String else { return nil }
                let year = item["ProductionYear"] as? Int
                return RemoteItem(
                    title: name,
                    subtitle: year.map { String($0) },
                    posterURL: "\(base)/Items/\(id)/Images/Primary?api_key=\(key)",
                    streamURL: URL(string: "\(base)/Videos/\(id)/stream?static=true&api_key=\(key)"),
                    mediaItem: nil)
            })
        }
    }
}

enum PlexClient {
    static func load(completion: @escaping ([RemoteItem]) -> Void) {
        let base = ServerSettings.base(ServerSettings.get("plexURL"))
        let token = ServerSettings.get("plexToken")
        guard !base.isEmpty, !token.isEmpty,
              let sectionsURL = URL(string: "\(base)/library/sections?X-Plex-Token=\(token)")
        else { completion([]); return }
        var req = URLRequest(url: sectionsURL)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        fetchJSON(req) { obj in
            let dirs = ((obj as? [String: Any])?["MediaContainer"] as? [String: Any])?["Directory"]
                as? [[String: Any]] ?? []
            let keys = dirs.compactMap { $0["key"] as? String }
            guard !keys.isEmpty else { completion([]); return }
            let group = DispatchGroup()
            let lock = NSLock()
            var all: [RemoteItem] = []
            for sectionKey in keys {
                guard let url = URL(string: "\(base)/library/sections/\(sectionKey)/all?X-Plex-Token=\(token)")
                else { continue }
                group.enter()
                var r = URLRequest(url: url)
                r.setValue("application/json", forHTTPHeaderField: "Accept")
                fetchJSON(r) { sectionObj in
                    let metadata = ((sectionObj as? [String: Any])?["MediaContainer"]
                        as? [String: Any])?["Metadata"] as? [[String: Any]] ?? []
                    let mapped: [RemoteItem] = metadata.compactMap { item in
                        guard let title = item["title"] as? String else { return nil }
                        let media = (item["Media"] as? [[String: Any]])?.first
                        let part = (media?["Part"] as? [[String: Any]])?.first
                        let partKey = part?["key"] as? String
                        let thumb = item["thumb"] as? String
                        let year = item["year"] as? Int
                        return RemoteItem(
                            title: title,
                            subtitle: year.map { String($0) },
                            posterURL: thumb.map { "\(base)\($0)?X-Plex-Token=\(token)" },
                            streamURL: partKey.flatMap { URL(string: "\(base)\($0)?X-Plex-Token=\(token)") },
                            mediaItem: nil)
                    }
                    lock.lock(); all.append(contentsOf: mapped); lock.unlock()
                    group.leave()
                }
            }
            group.notify(queue: .main) { completion(all) }
        }
    }
}

enum TraktClient {
    static func loadWatchlist(completion: @escaping ([RemoteItem]) -> Void) {
        let clientID = ServerSettings.get("traktClientID")
        let username = ServerSettings.get("traktUsername")
        guard !clientID.isEmpty, !username.isEmpty,
              let url = URL(string: "https://api.trakt.tv/users/\(username)/watchlist/movies")
        else { completion([]); return }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(clientID, forHTTPHeaderField: "trakt-api-key")
        fetchJSON(req) { obj in
            let list = obj as? [[String: Any]] ?? []
            completion(list.compactMap { entry in
                guard let movie = entry["movie"] as? [String: Any],
                      let title = movie["title"] as? String else { return nil }
                let ids = movie["ids"] as? [String: Any]
                let imdb = ids?["imdb"] as? String
                let year = movie["year"] as? Int
                var media: MediaItem?
                if let imdb = imdb, !imdb.isEmpty,
                   let data = try? JSONSerialization.data(withJSONObject: [
                       "id": imdb, "type": "movie", "name": title,
                       "year": year.map { String($0) } ?? "",
                       "poster": "https://images.metahub.space/poster/small/\(imdb)/img"
                   ]) {
                    media = try? JSONDecoder().decode(MediaItem.self, from: data)
                }
                return RemoteItem(title: title, subtitle: year.map { String($0) },
                                  posterURL: imdb.map {
                                      "https://images.metahub.space/poster/small/\($0)/img" },
                                  streamURL: nil, mediaItem: media)
            })
        }
    }
}

final class SettingsViewController: UITableViewController {
    private let fields: [(section: String, rows: [(key: String, label: String, placeholder: String, secure: Bool)])] = [
        ("Jellyfin", [("jellyfinURL", "Server URL", "http://192.168.1.10:8096", false),
                      ("jellyfinKey", "API Key", "Jellyfin API key", true)]),
        ("Plex", [("plexURL", "Server URL", "http://192.168.1.10:32400", false),
                  ("plexToken", "X-Plex-Token", "Plex token", true)]),
        ("Trakt (read-only watchlist)", [("traktClientID", "Client ID", "Your Trakt app client ID", false),
                                         ("traktUsername", "Username", "Trakt username", false)]),
        ("TMDB Catalogue (optional)", [("tmdbKey", "API Key / Read Token",
                                         "Your TMDB v3 key or v4 read token", true)]),
        ("About", [])
    ]
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
    }
    override func numberOfSections(in t: UITableView) -> Int { fields.count + 2 }
    override func tableView(_ t: UITableView, titleForHeaderInSection s: Int) -> String? {
        if s == fields.count { return "Profiles" }
        if s == fields.count + 1 { return "Privacy & Alerts" }
        return fields[s].section
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        if s == fields.count { return AppSettings.profiles.count + 1 }
        if s == fields.count + 1 { return 3 }
        return fields[s].rows.isEmpty ? 1 : fields[s].rows.count
    }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: "cell")
            ?? UITableViewCell(style: .value1, reuseIdentifier: "cell")
        cell.backgroundColor = Theme.background
        cell.accessoryView = nil
        if ip.section == fields.count {
            let profiles = AppSettings.profiles
            if ip.row < profiles.count {
                let profile = profiles[ip.row]
                cell.textLabel?.text = profile.name
                cell.textLabel?.textColor = .white
                cell.detailTextLabel?.text =
                    profile.id == AppSettings.currentProfile.id ? "Active" : nil
                cell.detailTextLabel?.textColor = Theme.secondary
                cell.accessoryType =
                    profile.id == AppSettings.currentProfile.id ? .checkmark : .none
                let dot = UIView(frame: CGRect(x: 0, y: 0, width: 18, height: 18))
                dot.backgroundColor = AppSettings.profileColors[
                    profile.colorIndex % AppSettings.profileColors.count]
                dot.layer.cornerRadius = 9
                cell.accessoryView = dot
            } else {
                cell.textLabel?.text = "Add Profile"
                cell.textLabel?.textColor = Theme.accent
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
            }
            return cell
        }
        if ip.section == fields.count + 1 {
            let rows = [
                ("PIN Lock", AppSettings.hasPIN ? "On" : "Off"),
                ("Kids Mode (hide Live TV & Providers)", AppSettings.kidsMode ? "On" : "Off"),
                ("New Episode Notifications", AppSettings.notificationsOn ? "On" : "Off")
            ]
            cell.textLabel?.text = rows[ip.row].0
            cell.textLabel?.textColor = .white
            cell.textLabel?.numberOfLines = 0
            cell.detailTextLabel?.text = rows[ip.row].1
            cell.detailTextLabel?.textColor = Theme.secondary
            cell.accessoryType = .disclosureIndicator
            return cell
        }
        let rows = fields[ip.section].rows
        if rows.isEmpty {
            cell.textLabel?.text = "CineFinder — catalogue via Cinemeta. Providers, playlists and servers are ones you add yourself. Credentials are stored on this device only."
            cell.textLabel?.numberOfLines = 0
            cell.textLabel?.textColor = Theme.secondary
            cell.detailTextLabel?.text = nil
            cell.accessoryType = .none
        } else {
            let row = rows[ip.row]
            cell.textLabel?.text = row.label
            cell.textLabel?.textColor = .white
            let value = ServerSettings.get(row.key)
            cell.detailTextLabel?.text = value.isEmpty ? "Not set"
                : (row.secure ? "••••••••" : value)
            cell.detailTextLabel?.textColor = Theme.secondary
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }
    private func downloadControls(name: String) -> UIView {
        let paused = DownloadManager.shared.isPaused(name)
        let failed = DownloadManager.shared.failedNames.contains(name)
        let pauseBtn = UIButton(type: .system)
        pauseBtn.setImage(UIImage(systemName: failed ? "arrow.clockwise.circle.fill" : (paused ? "play.circle.fill" : "pause.circle.fill"),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        pauseBtn.tintColor = Theme.accent
        pauseBtn.accessibilityLabel = failed ? "Retry download" : (paused ? "Resume download" : "Pause download")
        pauseBtn.addAction(UIAction { _ in
            if failed { DownloadManager.shared.retry(name: name) }
            else if paused { DownloadManager.shared.resume(name: name) }
            else { DownloadManager.shared.pause(name: name) }
        }, for: .touchUpInside)
        let cancelBtn = UIButton(type: .system)
        cancelBtn.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        cancelBtn.tintColor = .systemRed
        cancelBtn.accessibilityLabel = "Cancel download"
        cancelBtn.addAction(UIAction { [weak self] _ in self?.confirmCancel(name: name) },
                            for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [pauseBtn, cancelBtn])
        stack.axis = .horizontal; stack.spacing = 14
        stack.frame = CGRect(x: 0, y: 0, width: 84, height: 44)
        return stack
    }
    private func confirmCancel(name: String) {
        let a = UIAlertController(title: "Cancel download?",
            message: "\(name) will stop and its partial data will be removed.",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel Download", style: .destructive) { _ in
            DownloadManager.shared.cancel(name: name)
        })
        a.addAction(UIAlertAction(title: "Keep Downloading", style: .cancel))
        present(a, animated: true)
    }
    override func tableView(_ t: UITableView,
                            trailingSwipeActionsConfigurationForRowAt ip: IndexPath)
        -> UISwipeActionsConfiguration? {
        if Section(rawValue: ip.section) == .active, ip.row < active.count {
            let name = active[ip.row]
            let paused = DownloadManager.shared.isPaused(name)
            let pause = UIContextualAction(style: .normal,
                                           title: paused ? "Resume" : "Pause") { _, _, done in
                if paused { DownloadManager.shared.resume(name: name) }
                else { DownloadManager.shared.pause(name: name) }
                done(true)
            }
            pause.backgroundColor = Theme.accent
            let cancel = UIContextualAction(style: .destructive, title: "Cancel") {
                [weak self] _, _, done in
                self?.confirmCancel(name: name); done(true)
            }
            return UISwipeActionsConfiguration(actions: [cancel, pause])
        }
        if Section(rawValue: ip.section) == .completed, ip.row < files.count {
            let file = files[ip.row]
            let delete = UIContextualAction(style: .destructive, title: "Delete") {
                [weak self] _, _, done in
                try? FileManager.default.removeItem(at: file)
                self?.tableView.reloadData(); done(true)
            }
            return UISwipeActionsConfiguration(actions: [delete])
        }
        return nil
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        if ip.section == fields.count {
            let profiles = AppSettings.profiles
            if ip.row < profiles.count {
                AppSettings.selectProfile(profiles[ip.row])
                tableView.reloadData()
            } else {
                let alert = UIAlertController(title: "New Profile", message: nil,
                                              preferredStyle: .alert)
                alert.addTextField { $0.placeholder = "Name" }
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.addAction(UIAlertAction(title: "Add", style: .default) { [weak self] _ in
                    let name = alert.textFields?.first?.text?
                        .trimmingCharacters(in: .whitespaces) ?? ""
                    if !name.isEmpty {
                        AppSettings.addProfile(name: name)
                        self?.tableView.reloadData()
                    }
                })
                present(alert, animated: true)
            }
            return
        }
        if ip.section == fields.count + 1 {
            switch ip.row {
            case 0:
                if AppSettings.hasPIN {
                    let alert = UIAlertController(title: "PIN Lock", message: nil,
                                                  preferredStyle: .actionSheet)
                    alert.addAction(UIAlertAction(title: "Remove PIN", style: .destructive) {
                        [weak self] _ in
                        AppSettings.setPIN(nil)
                        self?.tableView.reloadData()
                    })
                    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                    alert.popoverPresentationController?.sourceView = view
                    present(alert, animated: true)
                } else {
                    let alert = UIAlertController(title: "Set PIN",
                        message: "4 digits. Asked on app open.", preferredStyle: .alert)
                    alert.addTextField {
                        $0.placeholder = "1234"; $0.keyboardType = .numberPad
                        $0.isSecureTextEntry = true
                    }
                    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                    alert.addAction(UIAlertAction(title: "Save", style: .default) {
                        [weak self] _ in
                        let pin = alert.textFields?.first?.text ?? ""
                        if pin.count == 4, pin.allSatisfy({ $0.isNumber }) {
                            AppSettings.setPIN(pin)
                        }
                        self?.tableView.reloadData()
                    })
                    present(alert, animated: true)
                }
            case 1:
                AppSettings.kidsMode.toggle()
                tableView.reloadData()
            default:
                AppSettings.notificationsOn.toggle()
                if AppSettings.notificationsOn {
                    EpisodeNotifier.requestPermission()
                    EpisodeNotifier.checkFavorites()
                }
                tableView.reloadData()
            }
            return
        }
        let rows = fields[ip.section].rows
        guard ip.row < rows.count else { return }
        let row = rows[ip.row]
        let alert = UIAlertController(title: row.label, message: nil, preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = row.placeholder
            $0.text = ServerSettings.get(row.key)
            $0.autocapitalizationType = .none
            $0.isSecureTextEntry = row.secure
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            ServerSettings.set(row.key,
                alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces) ?? "")
            self?.tableView.reloadData()
        })
        present(alert, animated: true)
    }
}


// Fixed-size library row: poster can never blow up the cell or squeeze the title.
final class LibraryCell: UITableViewCell {
    static let reuse = "LibraryCell"
    private static let imageCache = NSCache<NSString, UIImage>()
    let posterView = UIImageView()
    let titleLabel = UILabel()
    let subtitleLabel = UILabel()
    private var imageURLString: String?
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .default, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme.background
        posterView.contentMode = .scaleAspectFill
        posterView.clipsToBounds = true
        posterView.layer.cornerRadius = 6
        posterView.backgroundColor = Theme.card
        posterView.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.numberOfLines = 2
        titleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.textColor = Theme.secondary
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.numberOfLines = 1
        subtitleLabel.lineBreakMode = .byTruncatingTail
        let stack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        stack.axis = .vertical; stack.spacing = 3; stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(posterView)
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            posterView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            posterView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            posterView.widthAnchor.constraint(equalToConstant: 54),
            posterView.heightAnchor.constraint(equalToConstant: 80),
            posterView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 6),
            posterView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: posterView.trailingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -8)
        ])
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func prepareForReuse() {
        super.prepareForReuse()
        imageURLString = nil
        posterView.image = nil
        titleLabel.text = nil
        subtitleLabel.text = nil
        accessoryType = .none
        accessoryView = nil
    }
    func configure(title: String, subtitle: String?, poster: String?, titleColor: UIColor = .white,
                   multilineSubtitle: Bool = false) {
        subtitleLabel.numberOfLines = multilineSubtitle ? 0 : 1
        subtitleLabel.lineBreakMode = multilineSubtitle ? .byWordWrapping : .byTruncatingTail
        titleLabel.text = title
        titleLabel.textColor = titleColor
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = (subtitle ?? "").isEmpty
        imageURLString = poster
        posterView.image = UIImage(systemName: "film")
        posterView.tintColor = Theme.secondary
        guard let poster = poster,
              let url = URL(string: poster.replacingOccurrences(of: "/small/", with: "/medium/"))
        else { return }
        if let cached = Self.imageCache.object(forKey: poster as NSString) {
            posterView.image = cached; return
        }
        let requested = poster
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let full = UIImage(data: data) else { return }
            // Downsample to thumbnail size so scrolling stays smooth.
            let target = CGSize(width: 108, height: 160)
            let thumb = UIGraphicsImageRenderer(size: target).image { _ in
                full.draw(in: CGRect(origin: .zero, size: target))
            }
            Self.imageCache.setObject(thumb, forKey: requested as NSString)
            DispatchQueue.main.async {
                guard let self = self, self.imageURLString == requested else { return }
                self.posterView.image = thumb
            }
        }.resume()
    }
}

// MARK: - Expanded Library

final class Library2ViewController: UITableViewController, UIDocumentPickerDelegate {
    private enum Section: Int, CaseIterable {
        case continueWatching, favorites, history, local, servers
        var title: String {
            switch self {
            case .continueWatching: return "Continue Watching"
            case .favorites: return "Favorites"
            case .history: return "Watch History"
            case .local: return "Local Files"
            case .servers: return "My Servers & Trakt"
            }
        }
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "person.crop.circle"), style: .plain,
            target: self, action: #selector(profilesTapped))
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain,
                            target: self, action: #selector(settingsTapped)),
            UIBarButtonItem(image: UIImage(systemName: "folder.badge.plus"), style: .plain,
                            target: self, action: #selector(importTapped))
        ]
        tableView.register(LibraryCell.self, forCellReuseIdentifier: LibraryCell.reuse)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 92
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated); tableView.reloadData()
    }
    @objc private func profilesTapped() {
        let picker = ProfilePickerViewController()
        picker.modalPresentationStyle = .fullScreen
        present(picker, animated: true)
    }
    @objc private func settingsTapped() {
        navigationController?.pushViewController(SettingsViewController(), animated: true)
    }
    @objc private func importTapped() {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = true
        present(picker, animated: true)
    }
    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        for url in urls {
            let dest = FileStore.folder("Local").appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: url, to: dest)
        }
        tableView.reloadData()
    }
    override func numberOfSections(in t: UITableView) -> Int { Section.allCases.count }
    override func tableView(_ t: UITableView, titleForHeaderInSection s: Int) -> String? {
        Section(rawValue: s)?.title
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        switch Section(rawValue: s) {
        case .continueWatching: return max(ProgressStore.shared.entries.count, 1)
        case .favorites: return max(LibraryStore.shared.favorites.count, 1)
        case .history: return max(LibraryStore.shared.history.count, 1)
        case .local: return max(FileStore.files(in: "Local").count, 1)
        case .servers: return 3
        case .none: return 0
        }
    }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: LibraryCell.reuse, for: ip) as! LibraryCell
        func empty(_ text: String) {
            cell.configure(title: text, subtitle: nil, poster: nil, titleColor: Theme.secondary)
        }
        switch Section(rawValue: ip.section) {
        case .continueWatching:
            let list = ProgressStore.shared.entries
            if list.isEmpty { empty("Playback you pause will resume from here.") }
            else {
                let e = list[ip.row]
                let pct = e.duration > 0 ? Int(e.seconds / e.duration * 100) : 0
                cell.configure(title: e.title,
                               subtitle: "\(pct)% watched · \(Int(e.seconds / 60)) min in",
                               poster: e.posterURL ?? PosterLookup.poster(forTitle: e.title))
                cell.accessoryType = .disclosureIndicator
            }
        case .favorites, .history:
            let list = ip.section == Section.favorites.rawValue
                ? LibraryStore.shared.favorites : LibraryStore.shared.history
            if list.isEmpty {
                empty(ip.section == Section.favorites.rawValue
                      ? "No favorites yet — tap the heart on a title."
                      : "Titles you open will appear here.")
            } else {
                let item = list[ip.row]
                cell.configure(title: item.name,
                               subtitle: [item.yearText,
                                   item.ratingText.map { "★ \($0)" }]
                                   .compactMap { $0 }.joined(separator: " · "),
                               poster: item.poster)
                cell.accessoryType = .disclosureIndicator
            }
        case .local:
            let folder = "Local"
            let files = FileStore.files(in: folder)
            let active: [(key: String, value: Double)] = []
            if ip.row < active.count {
                cell.configure(title: active[ip.row].key,
                               subtitle: DownloadManager.shared.progressText(active[ip.row].key),
                               poster: nil)
            } else if files.isEmpty && active.isEmpty {
                empty(folder == "Local"
                      ? "Tap the folder icon to import video files (MP4/MOV/MKV and more)."
                      : "Downloaded files are in the Downloads tab.")
            } else if ip.row - active.count < files.count {
                let file = files[ip.row - active.count]
                cell.configure(title: file.lastPathComponent,
                               subtitle: FileStore.sizeText(file), poster: nil)
                cell.accessoryType = .disclosureIndicator
            }
        case .servers:
            let rows = [("Jellyfin", "Browse your Jellyfin library"),
                        ("Plex", "Browse your Plex library"),
                        ("Trakt Watchlist", "Your Trakt movie watchlist")]
            cell.configure(title: rows[ip.row].0, subtitle: rows[ip.row].1, poster: nil)
            cell.accessoryType = .disclosureIndicator
        case .none:
            break
        }
        return cell
    }
    private func downloadControls(name: String) -> UIView {
        let paused = DownloadManager.shared.isPaused(name)
        let failed = DownloadManager.shared.failedNames.contains(name)
        let pauseBtn = UIButton(type: .system)
        pauseBtn.setImage(UIImage(systemName: failed ? "arrow.clockwise.circle.fill" : (paused ? "play.circle.fill" : "pause.circle.fill"),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        pauseBtn.tintColor = Theme.accent
        pauseBtn.accessibilityLabel = failed ? "Retry download" : (paused ? "Resume download" : "Pause download")
        pauseBtn.addAction(UIAction { _ in
            if failed { DownloadManager.shared.retry(name: name) }
            else if paused { DownloadManager.shared.resume(name: name) }
            else { DownloadManager.shared.pause(name: name) }
        }, for: .touchUpInside)
        let cancelBtn = UIButton(type: .system)
        cancelBtn.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        cancelBtn.tintColor = .systemRed
        cancelBtn.accessibilityLabel = "Cancel download"
        cancelBtn.addAction(UIAction { [weak self] _ in self?.confirmCancel(name: name) },
                            for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [pauseBtn, cancelBtn])
        stack.axis = .horizontal; stack.spacing = 14
        stack.frame = CGRect(x: 0, y: 0, width: 84, height: 44)
        return stack
    }
    private func confirmCancel(name: String) {
        let a = UIAlertController(title: "Cancel download?",
            message: "\(name) will stop and its partial data will be removed.",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel Download", style: .destructive) { _ in
            DownloadManager.shared.cancel(name: name)
        })
        a.addAction(UIAlertAction(title: "Keep Downloading", style: .cancel))
        present(a, animated: true)
    }
    override func tableView(_ t: UITableView,
                            trailingSwipeActionsConfigurationForRowAt ip: IndexPath)
        -> UISwipeActionsConfiguration? {
        if Section(rawValue: ip.section) == .active, ip.row < active.count {
            let name = active[ip.row]
            let paused = DownloadManager.shared.isPaused(name)
            let pause = UIContextualAction(style: .normal,
                                           title: paused ? "Resume" : "Pause") { _, _, done in
                if paused { DownloadManager.shared.resume(name: name) }
                else { DownloadManager.shared.pause(name: name) }
                done(true)
            }
            pause.backgroundColor = Theme.accent
            let cancel = UIContextualAction(style: .destructive, title: "Cancel") {
                [weak self] _, _, done in
                self?.confirmCancel(name: name); done(true)
            }
            return UISwipeActionsConfiguration(actions: [cancel, pause])
        }
        if Section(rawValue: ip.section) == .completed, ip.row < files.count {
            let file = files[ip.row]
            let delete = UIContextualAction(style: .destructive, title: "Delete") {
                [weak self] _, _, done in
                try? FileManager.default.removeItem(at: file)
                self?.tableView.reloadData(); done(true)
            }
            return UISwipeActionsConfiguration(actions: [delete])
        }
        return nil
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        switch Section(rawValue: ip.section) {
        case .continueWatching:
            let list = ProgressStore.shared.entries
            guard ip.row < list.count else { return }
            let e = list[ip.row]
            if let url = URL(string: e.key), url.scheme != nil {
                PlayerPresenter.play(url: url, title: e.title, from: self, resumeKey: e.key,
                                     posterURL: e.posterURL ?? PosterLookup.poster(forTitle: e.title))
            }
        case .favorites, .history:
            let list = ip.section == Section.favorites.rawValue
                ? LibraryStore.shared.favorites : LibraryStore.shared.history
            guard ip.row < list.count else { return }
            navigationController?.pushViewController(
                DetailViewController(item: list[ip.row]), animated: true)
        case .local:
            let folder = "Local"
            let files = FileStore.files(in: folder)
            let activeCount = 0
            let idx = ip.row - activeCount
            guard idx >= 0, idx < files.count else { return }
            let file = files[idx]
            if FileStore.playableExtensions.contains(file.pathExtension.lowercased()) {
                PlayerPresenter.play(url: file, title: file.lastPathComponent, from: self)
            } else {
                let a = UIAlertController(title: "Unsupported format",
                    message: "This file type is not supported by the player.",
                    preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default))
                present(a, animated: true)
            }
        case .servers:
            let vc: RemoteListViewController
            switch ip.row {
            case 0: vc = RemoteListViewController(title: "Jellyfin") { JellyfinClient.load(completion: $0) }
            case 1: vc = RemoteListViewController(title: "Plex") { PlexClient.load(completion: $0) }
            default: vc = RemoteListViewController(title: "Trakt Watchlist") { TraktClient.loadWatchlist(completion: $0) }
            }
            navigationController?.pushViewController(vc, animated: true)
        case .none:
            break
        }
    }
    override func tableView(_ t: UITableView,
                            commit style: UITableViewCell.EditingStyle, forRowAt ip: IndexPath) {
        guard style == .delete else { return }
        switch Section(rawValue: ip.section) {
        case .continueWatching:
            let list = ProgressStore.shared.entries
            if ip.row < list.count { ProgressStore.shared.remove(key: list[ip.row].key) }
        case .local:
            let folder = "Local"
            let files = FileStore.files(in: folder)
            let activeCount = 0
            let idx = ip.row - activeCount
            if idx >= 0, idx < files.count {
                try? FileManager.default.removeItem(at: files[idx])
            }
        default:
            return
        }
        t.reloadData()
    }
}

// MARK: - Poster lookup (match title/filename to known catalogue items)

enum PosterLookup {
    static func poster(forTitle title: String) -> String? {
        let needle = normalize(title)
        guard !needle.isEmpty else { return nil }
        let items = LibraryStore.shared.favorites + LibraryStore.shared.history
        if let hit = items.first(where: { normalize($0.name) == needle }) {
            return hit.poster
        }
        return items.first(where: {
            let n = normalize($0.name)
            return !n.isEmpty && (needle.contains(n) || n.contains(needle))
        })?.poster
    }
    static func poster(forFilename filename: String) -> String? {
        poster(forTitle: (filename as NSString).deletingPathExtension)
    }
    private static func normalize(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "[._\\-]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "[^a-z0-9 ]", with: "", options: .regularExpression)
            .split(separator: " ")
            .filter { !["mkv","mp4","mov","2160p","1080p","720p","bluray","web","dl","x264","x265","hevc"].contains($0) }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Downloads tab

final class DownloadsViewController: UITableViewController {
    private enum Section: Int, CaseIterable {
        case active, completed
        var title: String { self == .active ? "Downloading" : "Downloaded" }
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.register(LibraryCell.self, forCellReuseIdentifier: LibraryCell.reuse)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 92
        NotificationCenter.default.addObserver(
            self, selector: #selector(reload), name: .cineDownloadsChanged, object: nil)
    }
    @objc private func reload() {
        guard isViewLoaded, view.window != nil else { return }
        tableView.reloadSections(IndexSet(integersIn: 0..<Section.allCases.count), with: .none)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        DispatchQueue.global(qos: .utility).async { DownloadManager.shared.recoverOrphans() }
        tableView.reloadData()
    }
    private var active: [String] { DownloadManager.shared.activeNames }
    private var files: [URL] { FileStore.files(in: "Downloads") }
    override func numberOfSections(in t: UITableView) -> Int { Section.allCases.count }
    override func tableView(_ t: UITableView, titleForHeaderInSection s: Int) -> String? {
        guard let section = Section(rawValue: s) else { return nil }
        if section == .completed {
            let total = files.reduce(Int64(0)) {
                $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            let size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            return "Downloaded · \(files.count) file\(files.count == 1 ? "" : "s") · \(size)"
        }
        return "Downloading · \(DownloadManager.freeText()) free"
    }
    override func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int {
        switch Section(rawValue: s) {
        case .active: return max(active.count, 1)
        case .completed: return max(files.count, 1)
        case .none: return 0
        }
    }
    override func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = t.dequeueReusableCell(withIdentifier: LibraryCell.reuse, for: ip) as! LibraryCell
        switch Section(rawValue: ip.section) {
        case .active:
            if active.isEmpty {
                cell.accessoryView = nil
                if let err = DownloadManager.shared.lastError {
                    cell.configure(title: "Last download problem (tap for details)",
                                   subtitle: err, poster: nil,
                                   titleColor: Theme.accent, multilineSubtitle: true)
                    cell.accessoryType = .disclosureIndicator
                } else {
                    cell.configure(title: "No active downloads.",
                                   subtitle: "Downloads keep running in the background.",
                                   poster: nil, titleColor: Theme.secondary)
                }
            } else {
                let name = active[ip.row]
                cell.configure(title: name,
                               subtitle: DownloadManager.shared.progressText(name),
                               poster: PosterLookup.poster(forFilename: name))
                cell.accessoryView = downloadControls(name: name)
            }
        case .completed:
            cell.accessoryView = nil
            if files.isEmpty {
                cell.configure(title: "Nothing downloaded yet.",
                               subtitle: "Use the download icon on a direct stream.",
                               poster: nil, titleColor: Theme.secondary)
            } else {
                let file = files[ip.row]
                cell.configure(title: file.lastPathComponent,
                               subtitle: FileStore.sizeText(file),
                               poster: PosterLookup.poster(forFilename: file.lastPathComponent))
                cell.accessoryType = .disclosureIndicator
            }
        case .none:
            break
        }
        return cell
    }
    private func downloadControls(name: String) -> UIView {
        let paused = DownloadManager.shared.isPaused(name)
        let failed = DownloadManager.shared.failedNames.contains(name)
        let pauseBtn = UIButton(type: .system)
        pauseBtn.setImage(UIImage(systemName: failed ? "arrow.clockwise.circle.fill" : (paused ? "play.circle.fill" : "pause.circle.fill"),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        pauseBtn.tintColor = Theme.accent
        pauseBtn.accessibilityLabel = failed ? "Retry download" : (paused ? "Resume download" : "Pause download")
        pauseBtn.addAction(UIAction { _ in
            if failed { DownloadManager.shared.retry(name: name) }
            else if paused { DownloadManager.shared.resume(name: name) }
            else { DownloadManager.shared.pause(name: name) }
        }, for: .touchUpInside)
        let cancelBtn = UIButton(type: .system)
        cancelBtn.setImage(UIImage(systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26)), for: .normal)
        cancelBtn.tintColor = .systemRed
        cancelBtn.accessibilityLabel = "Cancel download"
        cancelBtn.addAction(UIAction { [weak self] _ in self?.confirmCancel(name: name) },
                            for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [pauseBtn, cancelBtn])
        stack.axis = .horizontal; stack.spacing = 14
        stack.frame = CGRect(x: 0, y: 0, width: 84, height: 44)
        return stack
    }
    private func confirmCancel(name: String) {
        let a = UIAlertController(title: "Cancel download?",
            message: "\(name) will stop and its partial data will be removed.",
            preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel Download", style: .destructive) { _ in
            DownloadManager.shared.cancel(name: name)
        })
        a.addAction(UIAlertAction(title: "Keep Downloading", style: .cancel))
        present(a, animated: true)
    }
    override func tableView(_ t: UITableView,
                            trailingSwipeActionsConfigurationForRowAt ip: IndexPath)
        -> UISwipeActionsConfiguration? {
        if Section(rawValue: ip.section) == .active, ip.row < active.count {
            let name = active[ip.row]
            let paused = DownloadManager.shared.isPaused(name)
            let pause = UIContextualAction(style: .normal,
                                           title: paused ? "Resume" : "Pause") { _, _, done in
                if paused { DownloadManager.shared.resume(name: name) }
                else { DownloadManager.shared.pause(name: name) }
                done(true)
            }
            pause.backgroundColor = Theme.accent
            let cancel = UIContextualAction(style: .destructive, title: "Cancel") {
                [weak self] _, _, done in
                self?.confirmCancel(name: name); done(true)
            }
            return UISwipeActionsConfiguration(actions: [cancel, pause])
        }
        if Section(rawValue: ip.section) == .completed, ip.row < files.count {
            let file = files[ip.row]
            let delete = UIContextualAction(style: .destructive, title: "Delete") {
                [weak self] _, _, done in
                try? FileManager.default.removeItem(at: file)
                self?.tableView.reloadData(); done(true)
            }
            return UISwipeActionsConfiguration(actions: [delete])
        }
        return nil
    }
    override func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        t.deselectRow(at: ip, animated: true)
        if Section(rawValue: ip.section) == .active, active.isEmpty,
           let err = DownloadManager.shared.lastError {
            let a = UIAlertController(title: "Last download problem", message: err,
                                      preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Copy error", style: .default) { _ in
                UIPasteboard.general.string = err
            })
            a.addAction(UIAlertAction(title: "Clear", style: .destructive) { [weak self] _ in
                DownloadManager.shared.lastError = nil
                self?.tableView.reloadData()
            })
            a.addAction(UIAlertAction(title: "OK", style: .cancel))
            present(a, animated: true)
            return
        }
        guard Section(rawValue: ip.section) == .completed, ip.row < files.count else { return }
        let file = files[ip.row]
        if FileStore.playableExtensions.contains(file.pathExtension.lowercased()) {
            PlayerPresenter.play(url: file, title: file.lastPathComponent, from: self,
                                 posterURL: PosterLookup.poster(forFilename: file.lastPathComponent))
        } else {
            let a = UIAlertController(title: "Unsupported format",
                message: "This file type is not supported by the player.", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            present(a, animated: true)
        }
    }
    override func tableView(_ t: UITableView, canEditRowAt ip: IndexPath) -> Bool {
        (Section(rawValue: ip.section) == .completed && ip.row < files.count)
            || (Section(rawValue: ip.section) == .active && ip.row < active.count)
    }
    override func tableView(_ t: UITableView,
                            commit style: UITableViewCell.EditingStyle, forRowAt ip: IndexPath) {
        guard style == .delete, Section(rawValue: ip.section) == .completed,
              ip.row < files.count else { return }
        try? FileManager.default.removeItem(at: files[ip.row])
        t.reloadData()
    }
}

import UIKit
import AVKit
import SwiftTorrent

/// Magnet-link support for Stremio stream results.
/// This first implementation downloads the selected torrent before playback;
/// progressive piece-priority streaming is not exposed by the current engine.
@MainActor
final class TorrentPlaybackManager {
    static let shared = TorrentPlaybackManager()
    private var activeSession: Session?
    private var activeHandle: TorrentHandle?
    private var progressTask: Task<Void, Never>?

    private init() {}

    func downloadAndPlay(infoHash rawHash: String, from presenter: UIViewController) {
        let hash = rawHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hash.range(of: "^[A-Fa-f0-9]{40}$", options: .regularExpression) != nil
                || hash.range(of: "^[A-Z2-7]{32}$", options: .regularExpression) != nil else {
            showError("The provider returned an invalid torrent info hash.", on: presenter)
            return
        }

        let magnet = "magnet:?xt=urn:btih:\(hash)"
        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CineFinderTorrents", isDirectory: true)
        let alert = UIAlertController(title: "Preparing torrent", message: "Connecting to peers…", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.progressTask?.cancel()
            Task { await self?.activeHandle?.pause() }
        })
        presenter.present(alert, animated: true)

        progressTask?.cancel()
        progressTask = Task { [weak self, weak alert, weak presenter] in
            guard let self else { return }
            do {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                let settings = SessionSettings(
                    listenPort: 6881,
                    maxConnectionsPerTorrent: 35,
                    dhtEnabled: true,
                    dhtPort: 6881,
                    savePath: root.appendingPathComponent(hash, isDirectory: true).path
                )
                let session = Session(settings: settings)
                self.activeSession = session
                try await session.startDHT()
                let params = try AddTorrentParams.fromMagnet(magnet, savePath: settings.savePath)
                let handle = try await session.addTorrent(params)
                self.activeHandle = handle

                _ = try await handle.waitForMetadata(timeout: 120)
                while !Task.isCancelled {
                    let status = await handle.status()
                    let percent = Int(status.progress * 100)
                    await MainActor.run {
                        alert?.message = "Downloading \(status.name)…\n\(percent)% · \(status.numPeers) peers"
                    }
                    if status.progress >= 1.0 { break }
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                }
                guard !Task.isCancelled else { return }
                let files = await handle.getFiles() ?? []
                let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "mkv", "avi", "webm"]
                let candidates = files.filter {
                    videoExtensions.contains(URL(fileURLWithPath: $0.path).pathExtension.lowercased())
                }
                guard let selected = candidates.max(by: { $0.length < $1.length }) else {
                    throw TorrentPlaybackError.noVideo
                }
                let videoURL = URL(fileURLWithPath: settings.savePath).appendingPathComponent(selected.path)
                guard FileManager.default.fileExists(atPath: videoURL.path) else {
                    throw TorrentPlaybackError.fileMissing
                }
                await MainActor.run {
                    alert?.dismiss(animated: true) {
                        guard let presenter, presenter.presentedViewController == nil else { return }
                        let player = AVPlayerViewController()
                        player.player = AVPlayer(url: videoURL)
                        presenter.present(player, animated: true) { player.player?.play() }
                    }
                }
            } catch {
                await MainActor.run {
                    alert?.dismiss(animated: true) {
                        guard let presenter else { return }
                        self.showError(error.localizedDescription, on: presenter)
                    }
                }
            }
        }
    }

    private func showError(_ message: String, on presenter: UIViewController) {
        let alert = UIAlertController(title: "Torrent unavailable", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presenter.present(alert, animated: true)
    }
}

private enum TorrentPlaybackError: LocalizedError {
    case noVideo
    case fileMissing
    var errorDescription: String? {
        switch self {
        case .noVideo: return "The torrent metadata was received, but no supported video file was found."
        case .fileMissing: return "The downloaded video file could not be found."
        }
    }
}

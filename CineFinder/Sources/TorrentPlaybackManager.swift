import UIKit
import AVKit
import SwiftTorrent

/// Downloads a provider-supplied torrent using tracker URLs supplied by that provider.
/// This is download-then-play; progressive playback is not supported by SwiftTorrent.
@MainActor
final class TorrentPlaybackManager {
    static let shared = TorrentPlaybackManager()
    private var activeSession: Session?
    private var activeHandle: TorrentHandle?
    private var progressTask: Task<Void, Never>?

    private init() {}

    func downloadAndPlay(infoHash rawHash: String, trackerURLs rawTrackers: [String],
                         from presenter: UIViewController) {
        let hash = rawHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hash.range(of: "^[A-Fa-f0-9]{40}$", options: .regularExpression) != nil
                || hash.range(of: "^[A-Z2-7]{32}$", options: .regularExpression) != nil else {
            showError("The provider returned an invalid torrent info hash.", on: presenter)
            return
        }

        // Stremio-compatible providers encode trackers as "tracker:<announce URL>".
        let trackers = Array(Set(rawTrackers.compactMap { source -> String? in
            guard source.hasPrefix("tracker:") else { return nil }
            let value = String(source.dropFirst("tracker:".count))
            guard let url = URLComponents(string: value),
                  let scheme = url.scheme?.lowercased(),
                  ["http", "https", "udp"].contains(scheme),
                  url.host != nil else { return nil }
            return value
        }))
        guard !trackers.isEmpty else {
            showError("This provider returned a torrent hash but no usable tracker URLs. Choose a provider that supplies tracker sources. DHT peer discovery is not connected in this torrent engine.", on: presenter)
            return
        }

        let magnet = makeMagnet(hash: hash, trackers: trackers)
        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CineFinderTorrents", isDirectory: true)
        let savePath = root.appendingPathComponent(hash, isDirectory: true).path

        progressTask?.cancel()
        Task { await self.activeHandle?.pause() }

        let alert = UIAlertController(title: "Preparing torrent",
                                      message: "Contacting \(trackers.count) provider tracker(s)…",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            guard let self else { return }
            self.progressTask?.cancel()
            Task {
                await self.activeHandle?.pause()
                self.activeHandle = nil
            }
        })
        presenter.present(alert, animated: true)

        progressTask = Task { [weak self, weak alert, weak presenter] in
            guard let self else { return }
            var session: Session?
            var handle: TorrentHandle?
            do {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                let settings = SessionSettings(
                    listenPort: 0,
                    maxConnectionsPerTorrent: 35,
                    dhtEnabled: false,
                    savePath: savePath
                )
                let newSession = Session(settings: settings)
                session = newSession
                self.activeSession = newSession

                // Tracker announces are the peer-discovery path used by this engine.
                let params = try AddTorrentParams.fromMagnet(magnet, savePath: savePath)
                let newHandle = try await newSession.addTorrent(params)
                handle = newHandle
                self.activeHandle = newHandle

                await MainActor.run {
                    alert?.message = "Waiting for tracker peers and torrent metadata…"
                }
                _ = try await newHandle.waitForMetadata(timeout: 60)

                while !Task.isCancelled {
                    let status = await newHandle.status()
                    let percent = Int(status.progress * 100)
                    await MainActor.run {
                        alert?.message = "Downloading \(status.name)…\n\(percent)% · \(status.numPeers) peers"
                    }
                    if status.progress >= 1.0 { break }
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                }
                guard !Task.isCancelled else { return }

                let files = await newHandle.getFiles() ?? []
                let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "mkv", "avi", "webm"]
                let candidates = files.filter {
                    videoExtensions.contains(URL(fileURLWithPath: $0.path).pathExtension.lowercased())
                }
                guard let selected = candidates.max(by: { $0.length < $1.length }) else {
                    throw TorrentPlaybackError.noVideo
                }
                let videoURL = URL(fileURLWithPath: savePath).appendingPathComponent(selected.path)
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
                if let handle { await handle.pause() }
                if let session { try? await session.shutdown() }
                self.activeHandle = nil
                self.activeSession = nil
                await MainActor.run {
                    alert?.dismiss(animated: true) {
                        guard let presenter else { return }
                        let message: String
                        if error is TorrentError {
                            message = "No tracker peer supplied torrent metadata within 60 seconds. Try another provider or source. Details: \(error.localizedDescription)"
                        } else {
                            message = "Torrent operation failed: \(error.localizedDescription)"
                        }
                        self.showError(message, on: presenter)
                    }
                }
            }
        }
    }

    private func makeMagnet(hash: String, trackers: [String]) -> String {
        var parts = ["magnet:?xt=urn:btih:\(hash)"]
        for tracker in trackers {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+")
            let encoded = tracker.addingPercentEncoding(withAllowedCharacters: allowed) ?? tracker
            parts.append("tr=\(encoded)")
        }
        return parts.joined(separator: "&")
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

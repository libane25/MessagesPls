# CineFinder

Stremio-style iOS catalogue app (Swift/UIKit, Cinemeta catalogue, AVPlayer).
Unsigned IPA for TrollStore. Built by GitHub Actions (`cinefinder-build.yml`).

## Features
- Home: hero banner, Popular Movies/Series + genre carousels, ratings
- Search movies + series, detail pages (backdrop, cast, genres, runtime, IMDb ID),
  series seasons/episodes, trailer button, More Like This
- Providers: one-tap official (WatchHub, OpenSubtitles v3) or add any
  Stremio-compatible HTTPS manifest URL you are authorized to use.
  Direct MP4/HLS links play in-app; external links open in Safari.
  Torrent/YouTube stream results are shown as unsupported.
- Subtitles from OpenSubtitles v3, shown as overlay in the player
- Live TV: add your own M3U playlist by URL or file import, grouped/searchable channels
- Library: favorites, history, continue watching (resume), local file import
  (MP4/MOV/M4V; MKV not supported by built-in player), downloads of direct-link
  streams for offline play
- My servers: Jellyfin (URL + API key), Plex (URL + X-Plex-Token),
  Trakt watchlist (your own client ID + username, read-only).
  Credentials stored on-device in UserDefaults (v1).

## Install
Download the `CineFinder-unsigned-IPA` artifact from Actions and install with TrollStore.

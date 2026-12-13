# CineFinder

Modern Stremio-style iOS catalogue app (Swift/UIKit). Unsigned IPA for
TrollStore. Built by GitHub Actions (`cinefinder-build.yml`).

## Catalogue
- Default: Cinemeta (popular movies/series, genres, search, detail, episodes).
- Optional TMDB: add your own TMDB API key (v3 key or v4 read access token)
  in Library → Settings → TMDB Catalogue. Home then uses TMDB trending /
  popular / top-rated / upcoming rows with high-res posters and backdrops;
  titles resolve to IMDb IDs for metadata and providers. Netflix/Apple TV+
  have no public catalogue API, so TMDB is the closest equivalent.
  No key or TMDB failure falls back to Cinemeta automatically.

## Design
Auto-rotating hero carousel, poster rows with ratings, skeleton loading,
cinematic detail page (gradient backdrop, cast, episode thumbnails,
More Like This), search with trending/recent chips, dark theme.

## Player
Custom player: PiP, AirPlay, background audio, swipe brightness (left) /
volume (right), double-tap ±10s, speed, aspect fit/fill, subtitle
size/delay, resume. MKV/AVI etc. via VLCKit when included in the build.

## Features
- Providers: one-tap official (WatchHub, OpenSubtitles v3) or any
  Stremio-compatible HTTPS manifest URL you are authorized to use.
  Direct links play in-app; torrent/YouTube results are unsupported.
- Live TV: your own M3U playlists (URL/file), search, XMLTV EPG guide
  (now/next), logos.
- Library: favorites, history, continue watching, local imports,
  downloads, Jellyfin/Plex, Trakt watchlist (read-only).
- Profiles (per-profile favorites/history), PIN lock, kids mode
  (hides Live TV & Providers), new-episode notifications for favorite
  series, iCloud sync of favorites/history when available.
- Credentials stored on-device in UserDefaults (v1).

## Install
Download the `CineFinder-unsigned-IPA` artifact from Actions and install
with TrollStore.

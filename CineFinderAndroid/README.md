# CineFinder for Android

Flutter (Material 3) Android version of CineFinder. Additive only — the iOS
app in `../CineFinder/` is untouched.

- **Design:** Material 3 dark cinematic theme, violet accent, floating
  frosted-glass pill bottom nav + glass top bars (iOS-27-style glass),
  28dp cards, 16dp poster corners.
- **Home:** hero carousel, filter pills, and genuinely distinct sections
  (Trending, Popular Movies/Series, Top Rated, New Releases, genre rows).
  Each row uses a different Cinemeta catalogue slice (sort catalogue +
  genre extra + skip offset) and is deduped by id against every row above
  it, so titles never repeat down the page. Numbered Top 10, Continue
  Watching with progress + poster, skeleton loading, pull to refresh.
- **Catalogue:** Cinemeta (`v3-cinemeta.strem.io`) — top/year/imdbRating
  catalogues, genre/search/skip extras, meta with seasons/episodes.
- **Providers:** user-added Stremio add-on manifest URLs; one-tap official
  WatchHub + OpenSubtitles v3. No stream sources ship with the app.
  Direct URL streams play/download in-app. Hash-based torrent streams can
  be resolved through connected Real-Debrid, TorBox, Premiumize or AllDebrid accounts.
  Debrid API tokens are encrypted with Android Keystore; torrent trackers
  supplied by add-ons are carried into magnet links. Video file selection
  uses the provider file index when available, otherwise the largest video file.
- **Player:** media_kit (libmpv, MKV), landscape fullscreen, tap controls,
  seek, ±10s, speed, aspect modes (Fit/Fill/Stretch/16:9/4:3, persisted),
  brightness/volume vertical swipes, external .srt/.vtt subtitles with
  size + delay, provider subtitles, resume position, PiP.

- **Android TV:** automatic Leanback/TV detection with a D-pad side rail and remote-friendly navigation. TV launch support is enabled in the Android manifest.
- **Phone → TV setup:** on the TV open Library → Receive from phone to show a one-time QR code. On your phone open Library → Send to TV and scan it. Providers, Real-Debrid, TorBox, Premiumize and AllDebrid credentials, Live TV playlist, My List, history and Continue Watching are transferred over the same local network. The pairing expires after five minutes and is single-use. Debrid tokens are stored encrypted with Android Keystore on each device; transfer only on a trusted private Wi-Fi network.

- **Downloads:** direct-stream downloads with working pause (keeps partial
  file), resume (Range request), cancel (deletes partial), speed MB/s +
  ETA, persisted state, free-space display.
- **Live TV:** M3U playlist by URL, searchable channels with logos, HLS
  playback. **Library:** My List, history, local file playback, settings.

## Build

CI: `.github/workflows/cinefinder-android.yml` builds a release arm64 APK
(debug signing, sideload-ready) and uploads artifact
`CineFinder-Android-APK`. The Gradle wrapper jar and launcher icons are
generated in CI (binary files are not committed).

Locally: `flutter pub get && python3 tools/make_icon.py &&
dart run flutter_launcher_icons && flutter build apk --release`.

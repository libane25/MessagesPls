# CineFinder
Native iOS app for TrollStore. Hybrid discovery: searchable openly licensed archive films plus official free streaming services.

- Internet Archive adapter searches films and only offers direct MP4 playback when metadata explicitly states Public Domain or Creative Commons.
- Built-in AVPlayer.
- Official destinations: SVT Play, ARTE, Plex and Pluto TV.
- Modular MovieSource protocol for future authorized adapters.

## Build
GitHub Actions workflow builds an unsigned IPA on the `cinefinder` branch. Download the `CineFinder-unsigned-IPA` artifact from Actions and install with TrollStore.

This app does not extract DRM-protected manifests, bypass subscriptions or scrape unauthorized copyrighted streams. Rights metadata can be incomplete or incorrect; review before redistribution.

Current MVP: Internet Archive is the only searchable adapter. Official services open at their own sites; catalogues are not indexed in-app.

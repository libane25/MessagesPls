# CineFinder

Native iOS movie and series discovery app for TrollStore, built around the Stremio add-on protocol.

## What this build includes

- **Cinemeta catalogue**: popular movies and series, title search, posters, IMDb ratings, release information and descriptions.
- **Details pages**: movie/series metadata and IMDb identifiers.
- **Provider manager**: add and remove Stremio-compatible HTTPS add-ons using their manifest URL.
- **Stream discovery**: requests stream results from installed providers that declare support for the selected media type and IMDb ID prefix.
- **Playback**: direct HTTP(S) stream URLs are handed to AVPlayer; HTTPS external provider URLs open in Safari view.
- **Pagination**: catalogue pages load as you scroll.

## Build and install

GitHub Actions builds an unsigned IPA. Download the `CineFinder-unsigned-IPA` artifact and install it with TrollStore.

## Provider and copyright notes

CineFinder implements the public Stremio add-on request pattern (manifest, catalog, meta, stream). Add only providers and sources you are authorized to access. The app does not defeat DRM, bypass paywalls or subscription checks, or extract protected media from websites. A provider returning a URL does not itself establish that you have rights to view or redistribute the content.

## Current limitations

- Cinemeta is the built-in catalogue. Stream providers must be added by the user; no third-party stream providers are bundled.
- Direct HTTP(S) video URLs are supported by AVPlayer. Torrent, YouTube-specific, DRM-protected, and other specialized stream types are not implemented.
- This build has not yet been tested on a physical iPhone.

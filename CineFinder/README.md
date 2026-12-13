# CineFinder

Native iOS movie and series discovery app for TrollStore, built around the Stremio add-on protocol. Swift + UIKit, dark theme, iOS 14+.

## Features

- **Catalogue-first home**: featured hero banner plus horizontal poster rows — Popular Movies, Popular Series, and Action/Comedy/Drama genre rows from Cinemeta, with posters, year and IMDb rating badges. Pull to refresh; error state with Retry.
- **Search**: movies and series together, poster grid, pagination.
- **Details**: backdrop + poster, rating, year, runtime, genres, description, cast/director, IMDb ID, favorite (heart) button.
- **Series episodes**: season/episode list from Cinemeta metadata; selecting an episode loads its sources.
- **Providers**: add Stremio-compatible providers by HTTPS manifest URL, list and remove them (Providers tab). Sources are grouped by provider name.
- **Playback**: direct HTTP(S) video URLs play in the built-in AVPlayer; HTTPS external URLs open in Safari. Torrent (`infoHash`) and YouTube (`ytId`) streams show an unsupported message.
- **Library**: favorites and watch history, stored locally.

## Adding a provider

Open the **Providers** tab, tap **+**, and paste the provider's HTTPS manifest URL (usually ending in `/manifest.json`). CineFinder checks that the manifest declares a `stream` resource, then queries it for titles you open. Only add providers and sources you are authorized to access — no providers are bundled, and the app does not bypass DRM, paywalls, or subscription checks.

## Build and install

GitHub Actions (`.github/workflows/cinefinder-build.yml`, branch `cinefinder`) builds an unsigned IPA with XcodeGen. Download the `CineFinder-unsigned-IPA` artifact and install `CineFinder-unsigned.ipa` with TrollStore.

## Limitations

- Cinemeta is the built-in catalogue; stream providers must be added by the user.
- No torrent, YouTube-specific, DRM-protected, or provider-authenticated stream support.
- Catalogue decoding is tolerant of Cinemeta's mixed types (e.g. `year` as string) and skips individual malformed items instead of failing the whole list.

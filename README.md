# MessagesLT

Rootless jailbreak tweak for the Messages app, based on the original
MessagesPls by Eric Rabil.

## What it does

SMS media trim limits match the iMessage limit, so longer videos/audio
can be trimmed and sent over SMS the same way as iMessage.

## Preferences

Settings > MessagesLT:

- **Enabled** (default on)
- **Trim limit (seconds)** slider: 0 = match the iMessage limit
  (original behaviour); above 0 = custom limit in seconds.

## Package

- Package id: `com.libane25.messageslt`
- Rootless (`iphoneos-arm64`, arm64/arm64e), iOS 14+ target
- Depends: mobilesubstrate, preferenceloader

Build with Theos: `make package` (GitHub Actions builds the .deb on push).

# MessagesPls

A reconstructed, experimental rootless jailbreak tweak for **iOS 17.0 / Dopamine**, targeting the native Messages app.

## Goals

- Preserve the original MessagesPls video-trimming behavior recovered from the user-provided ARM64/ARM64e package.
- Add a **Files** entry directly to the native Messages `+` attachment menu.
- Select and attach arbitrary document types (including IPA, PDF, ZIP and other files) without converting them to photos or videos.
- Add a Preferences bundle for independent feature switches and attachment warnings.

## Current status

This repository is a **source reconstruction**, not the original author's source code. The supplied package contained a compiled `MessagesPls.dylib` and injection filter only.

The original binary was inspected as a reference. Its relevant hooks target `CKConversation` media-trimming methods:

- `_sms_maxTrimDurationForMediaType:`
- `_iMessage_maxTrimDurationForMediaType:`
- `maxTrimDurationForMediaType:`

The reverse-engineered behavior appears to redirect the SMS duration query to the iMessage query and normalize the media-type argument to zero. This description is based on binary inspection and must be verified against runtime behavior on iOS 17.0.

## Important attachment limitation

The Files feature is not yet implemented. The intended route is to add an item to ChatKit's native attachment menu, present Apple's document picker, then hand the selected file to Messages' attachment pipeline. Private ChatKit menu APIs are version-specific and must be verified on the target iOS build. Apple's Messages framework APIs for iMessage apps are not automatically equivalent to injection into the native Messages app.

No claim is made that arbitrary file sizes or file types bypass Apple's transport limits.

## Target

- Device: iPhone 14 Pro
- iOS: 17.0
- Jailbreak: Dopamine
- Package: rootless
- Theos: clang / iPhoneOS SDK

## Build

Install Theos and an iOS SDK, then run:

```sh
make package
```

This project is an initial scaffold. Do not install experimental builds on a primary device without a recovery path and testing.

## Credits and provenance

The original binary was supplied by the repository owner for analysis. This repository does not include that third-party compiled binary. The reconstructed source should be treated as independent, experimental work until its behavior is validated.


Build workflow: rootless development package on pushes to main. The current source is experimental and does not yet complete native Files-menu integration.


Experimental Files attachment implementation is under active development.

Build trigger: corrected menu layout newline.

# Development notes

## Current implementation boundary

The repository contains a rootless Theos scaffold, a multi-file document picker helper, and an on-device ChatKit runtime probe. It does **not** yet insert a Files button into the native Messages attachment menu or submit selected files to an iMessage conversation.

This boundary is deliberate. The picker, native menu integration, and attachment submission are separate parts. Guessing a private selector or sending through the wrong composer can crash Messages or silently use the SMS/MMS path.

## Runtime probe

```sh
log show --last 5m --style compact --predicate 'process == "MobileSMS" AND eventMessage CONTAINS "MessagesPls"'
```

Install the development package, open Messages, then collect the `[MessagesPls][probe]` lines. The probe reports the methods and Objective-C type encodings actually present on the device for:

- `CKAppMenuDataSource`
- `CKAppMenuItem`
- `CKAppMenuViewController`
- `CKAppMenuCollectionViewCell`
- `CKEntryViewPlusButton`
- `CKEntryViewButton`
- `CKSMSComposeController`
- `CKChatController`
- `CKChatInputController`
- `CKConversation`

These names are research targets, not proof that each class participates in the iOS 17.0 attachment menu.

## Next implementation steps

1. Use the iPhone 14 Pro's iOS 17.0 runtime probe output to identify the actual menu data source, item model, and selection callback.
2. Add a Files item using the verified menu model and callback, preserving Apple's existing items and ordering.
3. Present `MPLFilesPicker` from the correct Messages view controller.
4. Identify the iMessage conversation's actual generic-file attachment submission path. Do not substitute `CKSMSComposeController`'s legacy SMS/MMS insertion path without proving it is used for iMessage.
5. Preserve original filename and bytes; verify UTI, multi-selection, cancellation, iCloud/provider files, and large-file behavior.
6. Reconstruct the original video hooks from the supplied dylib with exact method encodings and original-IMP chaining before enabling them in source.

## Document picker behavior

The helper uses `UIDocumentPickerViewController` with `UTTypeItem`, multiple selection, and `asCopy:YES`. This asks the document picker to provide local copies, so sandbox-owned URLs are accepted even when `startAccessingSecurityScopedResource` would return false. The attachment pipeline must still handle file lifetime and cleanup.

## Research references

Public runtime-header indexes list the `CKAppMenu*` classes in iOS 17.1 ChatKit, and iOS 17.1 headers are useful clues. They are not a substitute for checking the user's exact iOS 17.0 build. The runtime probe is intended to close that gap.

Apple's public Messages framework documents `MSConversation` attachment insertion APIs for iMessage app extensions. That does not automatically make those APIs callable as the native Messages app's private attachment pipeline.

## Test matrix

- iOS 17.0, iPhone 14 Pro, Dopamine rootless
- IPA, PDF, ZIP, TXT, MP4, and an unknown extension
- Single and multiple selection
- iCloud Drive and On My iPhone
- Cancel picker
- Large file and low-storage conditions
- iMessage recipient and SMS fallback behavior

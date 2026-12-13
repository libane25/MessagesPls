# Development notes

## Current implementation boundary

The repository currently contains a build scaffold and a standalone multi-file document picker helper. It does **not** yet insert a Files button into the native Messages attachment menu, nor does it send the selected URLs.

This separation is deliberate: selecting a file and attaching it to a conversation are distinct operations. A selected URL must be copied or security-scoped access retained for the duration of the attachment operation. The Messages integration must then use a verified iOS 17.0 API/selector.

## Next reverse-engineering tasks

1. Inspect the iOS 17.0 ChatKit runtime classes and selectors on-device.
2. Identify the exact model/provider used to populate `CKAppMenuViewController` / `CKAppMenuDataSource` (names from nearby iOS headers are clues, not proof of the 17.0 ABI).
3. Add a native menu item without changing existing items or ordering.
4. Present `MPLFilesPicker` from the correct Messages view controller.
5. Inspect the native Messages attachment path and identify a supported way to create a generic file attachment from a URL.
6. Verify filename, UTI, multi-selection, cancellation, security-scoped URL lifetime, and large-file behavior.
7. Reconstruct the original video hooks from the supplied dylib with exact method encodings and original-IMP chaining before enabling them in source.

## Document picker behavior

The helper uses `UIDocumentPickerViewController` with `UTTypeItem` and multiple selection. It requests copies so the selected URLs can be handled without relying on a provider's transient URL. The current helper is a starting point and needs lifecycle/security-scope review before integration.

## Test matrix

- iOS 17.0, iPhone 14 Pro, Dopamine rootless
- IPA, PDF, ZIP, TXT, MP4, and an unknown extension
- Single and multiple selection
- iCloud Drive and On My iPhone
- Cancel picker
- Large file and low-storage conditions
- iMessage recipient and SMS fallback behavior

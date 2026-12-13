#import "FilesPicker.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

static const void *MPLPickerDelegateKey = &MPLPickerDelegateKey;

@interface MPLDocumentPickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, copy) void (^completion)(NSArray<NSURL *> *urls);
@end

@implementation MPLDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller
 didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    // The picker is created with asCopy:YES. The returned URLs are copies in
    // this app's sandbox, so do not reject them when security-scoped access
    // returns NO (that is normal for sandbox-owned URLs).
    NSArray<NSURL *> *selectedURLs = [urls copy] ?: @[];
    if (self.completion) self.completion(selectedURLs);
    self.completion = nil;
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    if (self.completion) self.completion(@[]);
    self.completion = nil;
}

@end

@implementation MPLFilesPicker

+ (void)presentFromViewController:(UIViewController *)presenter
                       completion:(void (^)(NSArray<NSURL *> *urls))completion {
    if (!presenter || !completion) return;

    MPLDocumentPickerDelegate *delegate = [MPLDocumentPickerDelegate new];
    delegate.completion = completion;

    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem]
                                                                    asCopy:YES];
    picker.allowsMultipleSelection = YES;
    picker.delegate = delegate;

    // Keep the delegate alive until UIKit dismisses/releases the picker.
    objc_setAssociatedObject(picker, MPLPickerDelegateKey,
                             delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [presenter presentViewController:picker animated:YES completion:nil];
}

@end

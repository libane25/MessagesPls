#import "FilesPicker.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface MPLDocumentPickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, copy) void (^completion)(NSArray<NSURL *> *urls);
@end

@implementation MPLDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller
 didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSMutableArray<NSURL *> *securedURLs = [NSMutableArray array];
    for (NSURL *url in urls) {
        BOOL accessed = [url startAccessingSecurityScopedResource];
        if (accessed) {
            [securedURLs addObject:url];
        }
    }
    if (self.completion) self.completion(securedURLs);
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    if (self.completion) self.completion(@[]);
}

@end

@implementation MPLFilesPicker

+ (void)presentFromViewController:(UIViewController *)presenter
                       completion:(void (^)(NSArray<NSURL *> *urls))completion {
    if (!presenter) return;

    MPLDocumentPickerDelegate *delegate = [MPLDocumentPickerDelegate new];
    delegate.completion = completion;

    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeItem]
                                                                    asCopy:YES];
    picker.allowsMultipleSelection = YES;

    // Retain delegate for the lifetime of the picker.
    objc_setAssociatedObject(picker, @selector(presentFromViewController:completion:),
                             delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    picker.delegate = delegate;
    [presenter presentViewController:picker animated:YES completion:nil];
}

@end

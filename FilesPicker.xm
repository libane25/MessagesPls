#import "FilesPicker.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <stdio.h>

static const void *MPLPickerDelegateKey = &MPLPickerDelegateKey;
static NSMutableArray *MPLRetainedDelegates = nil;
static void MPLPickerLog(NSString *message) {
    NSLog(@"[MessagesPls] %@",message);
    NSString *path=@"/var/mobile/Library/Logs/MessagesPls.log";
    FILE *file=fopen(path.fileSystemRepresentation,"a");
    if(file){ NSString *line=[NSString stringWithFormat:@"%@ [MessagesPls] %@\n",[NSDate date],message]; fputs(line.UTF8String,file); fclose(file); }
}

@interface MPLDocumentPickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, copy) void (^completion)(NSArray<NSURL *> *urls);
@end

@implementation MPLDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller
 didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    // The picker is created with asCopy:YES. The returned URLs are copies in
    // this app's sandbox, so do not reject them when security-scoped access
    // returns NO (that is normal for sandbox-owned URLs).
    MPLPickerLog([NSString stringWithFormat:@"PICKER didPickDocumentsAtURLs count=%lu",(unsigned long)urls.count]);
    NSArray<NSURL *> *selectedURLs = [urls copy] ?: @[];
    if (self.completion) self.completion(selectedURLs);
    self.completion = nil;
    [MPLRetainedDelegates removeObject:self];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
 didPickDocumentAtURL:(NSURL *)url {
    MPLPickerLog([NSString stringWithFormat:@"PICKER didPickDocumentAtURL %@",url]);
    if (self.completion) self.completion(url ? @[url] : @[]);
    self.completion = nil;
    [MPLRetainedDelegates removeObject:self];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    MPLPickerLog(@"PICKER cancelled");
    if (self.completion) self.completion(@[]);
    self.completion = nil;
    [MPLRetainedDelegates removeObject:self];
}

@end

@implementation MPLFilesPicker

+ (void)presentFromViewController:(UIViewController *)presenter
                       completion:(void (^)(NSArray<NSURL *> *urls))completion {
    if (!presenter || !completion) return;

    MPLDocumentPickerDelegate *delegate = [MPLDocumentPickerDelegate new];
    delegate.completion = completion;
    if (!MPLRetainedDelegates) MPLRetainedDelegates = [NSMutableArray array];
    [MPLRetainedDelegates addObject:delegate];
    MPLPickerLog(@"PICKER presenting");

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

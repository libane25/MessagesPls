#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <stdlib.h>
#import <stdio.h>
#import <stdarg.h>
#import "FilesPicker.h"

static const void *MPLFilesButtonKey = &MPLFilesButtonKey;
static __weak UIViewController *MPLActiveComposeController = nil;
static __weak id MPLActiveChatController = nil;

static void MPLLog(NSString *format, ...) {
    va_list args; va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"%@", message);
    NSString *directory=@"/var/mobile/Library/Logs";
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path=[directory stringByAppendingPathComponent:@"MessagesPls.log"];
    FILE *file=fopen(path.fileSystemRepresentation,"a");
    if(file){ NSString *line=[NSString stringWithFormat:@"%@ %@\n",[NSDate date],message]; fputs(line.UTF8String,file); fclose(file); }
}

static UIViewController *MPLFindComposeController(UIViewController *vc) {
    if (!vc) return nil;
    Class composeClass = NSClassFromString(@"CKSMSComposeController");
    if (composeClass && [vc isKindOfClass:composeClass]) return vc;
    UIViewController *found=MPLFindComposeController(vc.presentedViewController);
    if(found) return found;
    for(UIViewController *child in vc.childViewControllers){ found=MPLFindComposeController(child); if(found) return found; }
    return nil;
}

static UIViewController *MPLCurrentComposeController(void) {
    if (MPLActiveComposeController) return MPLActiveComposeController;
    for(UIWindow *window in UIApplication.sharedApplication.windows){
        if(window.isKeyWindow){
            UIViewController *found=MPLFindComposeController(window.rootViewController);
            if(found) return found;
        }
    }
    return nil;
}

static NSString *MPLMIMETypeForURL(NSURL *url) {
    if (@available(iOS 14.0, *)) {
        UTType *type = [UTType typeWithFilenameExtension:url.pathExtension];
        NSString *mime = type.preferredMIMEType;
        if (mime.length) return mime;
    }
    CFStringRef uti = UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension,
        (__bridge CFStringRef)(url.pathExtension ?: @""), NULL);
    if (uti) {
        CFStringRef mimeRef = UTTypeCopyPreferredTagWithClass(uti, kUTTagClassMIMEType);
        CFRelease(uti);
        if (mimeRef) {
            NSString *mime = [(__bridge NSString *)mimeRef copy];
            CFRelease(mimeRef);
            if (mime.length) return mime;
        }
    }
    return @"application/octet-stream";
}

static void MPLInsertFiles(NSArray<NSURL *> *urls) {
    UIViewController *compose=MPLCurrentComposeController();
    MPLLog(@"[MessagesPls] INSERT START count=%lu compose=%p class=%@",(unsigned long)urls.count,compose,compose ? NSStringFromClass(object_getClass(compose)) : @"nil");
    if(!compose){ MPLLog(@"[MessagesPls] ERROR: compose controller is nil; picker returned files but there is nowhere to insert them"); return; }

    SEL urlSEL=NSSelectorFromString(@"insertAttachmentWithURL:andDescription:");
    SEL dataSEL=NSSelectorFromString(@"insertData:MIMEType:exportedFilename:");
    SEL filenameSEL=NSSelectorFromString(@"insertFilename:MIMEType:exportedFilename:options:");
    for(NSURL *url in urls) {
        @autoreleasepool {
            BOOL scoped=[url startAccessingSecurityScopedResource];
            NSError *copyError=nil;
            NSString *tempDir=[NSTemporaryDirectory() stringByAppendingPathComponent:@"MessagesPls"];
            [[NSFileManager defaultManager] createDirectoryAtPath:tempDir withIntermediateDirectories:YES attributes:nil error:nil];
            NSString *name=url.lastPathComponent.length ? url.lastPathComponent : @"attachment";
            NSString *destination=[tempDir stringByAppendingPathComponent:name];
            [[NSFileManager defaultManager] removeItemAtPath:destination error:nil];
            BOOL copied=[[NSFileManager defaultManager] copyItemAtURL:url toURL:[NSURL fileURLWithPath:destination] error:&copyError];
            if(scoped) [url stopAccessingSecurityScopedResource];
            if(!copied){ MPLLog(@"[MessagesPls] COPY FAILED name=%@ error=%@",name,copyError); continue; }

            NSURL *localURL=[NSURL fileURLWithPath:destination];
            NSString *mime=MPLMIMETypeForURL(localURL);
            BOOL accepted=YES;
            SEL acceptsSEL=NSSelectorFromString(@"acceptsMIMEType:");
            Class composeClass=object_getClass(compose);
            if([composeClass respondsToSelector:acceptsSEL]) {
                accepted=((BOOL(*)(id,SEL,id))[composeClass methodForSelector:acceptsSEL])(composeClass,acceptsSEL,mime);
            }
            MPLLog(@"[MessagesPls] FILE READY name=%@ bytes=%llu mime=%@ accepts=%d path=%@",name,
                (unsigned long long)[[[NSFileManager defaultManager] attributesOfItemAtPath:destination error:nil] fileSize],mime,accepted,destination);

            BOOL inserted=NO;
            // Primary path: CKChatController appendCompositionFromItemProviders:
            // is the paste/drop route and accepts generic files, unlike
            // insertAttachmentWithURL: which rejects non-media MIME types.
            id chatController=MPLActiveChatController;
            SEL appendSEL=NSSelectorFromString(@"appendCompositionFromItemProviders:");
            if(chatController && [chatController respondsToSelector:appendSEL]) {
                NSItemProvider *provider=[[NSItemProvider alloc] initWithContentsOfURL:localURL];
                if(provider) {
                    MPLLog(@"[MessagesPls] TRY ITEMPROVIDER uti=%@",provider.registeredTypeIdentifiers);
                    ((void(*)(id,SEL,id))[chatController methodForSelector:appendSEL])(chatController,appendSEL,@[provider]);
                    inserted=YES;
                    MPLLog(@"[MessagesPls] ITEMPROVIDER append dispatched");
                } else {
                    MPLLog(@"[MessagesPls] ITEMPROVIDER creation failed for %@",name);
                }
            } else {
                MPLLog(@"[MessagesPls] ITEMPROVIDER path unavailable chatController=%p",chatController);
            }
            if(!inserted && [compose respondsToSelector:urlSEL]) {
                Method m=class_getInstanceMethod(object_getClass(compose),urlSEL);
                MPLLog(@"[MessagesPls] TRY URL method encoding=%s",m ? method_getTypeEncoding(m) : "unknown");
                inserted=((BOOL(*)(id,SEL,id,id))[compose methodForSelector:urlSEL])(compose,urlSEL,localURL,name);
                MPLLog(@"[MessagesPls] URL INSERT result=%d",inserted);
            } else {
                MPLLog(@"[MessagesPls] URL INSERT selector missing");
            }

            if(!inserted && [compose respondsToSelector:dataSEL]) {
                NSError *readError=nil;
                NSData *data=[NSData dataWithContentsOfURL:localURL options:NSDataReadingMappedIfSafe error:&readError];
                if(data) {
                    Method m=class_getInstanceMethod(object_getClass(compose),dataSEL);
                    MPLLog(@"[MessagesPls] TRY DATA method encoding=%s bytes=%lu",m ? method_getTypeEncoding(m) : "unknown",(unsigned long)data.length);
                    inserted=((BOOL(*)(id,SEL,id,id,id))[compose methodForSelector:dataSEL])(compose,dataSEL,data,mime,name);
                    MPLLog(@"[MessagesPls] DATA INSERT result=%d",inserted);
                } else {
                    MPLLog(@"[MessagesPls] DATA READ FAILED name=%@ error=%@",name,readError);
                }
            }

            if(!inserted && [compose respondsToSelector:filenameSEL]) {
                Method m=class_getInstanceMethod(object_getClass(compose),filenameSEL);
                MPLLog(@"[MessagesPls] TRY FILENAME method encoding=%s",m ? method_getTypeEncoding(m) : "unknown");
                inserted=((BOOL(*)(id,SEL,id,id,id,id))[compose methodForSelector:filenameSEL])(compose,filenameSEL,destination,mime,name,@{});
                MPLLog(@"[MessagesPls] FILENAME INSERT result=%d",inserted);
            }

            if(inserted) {
                SEL showSEL=NSSelectorFromString(@"showInsertedItemInEntryView");
                if([compose respondsToSelector:showSEL]) ((void(*)(id,SEL))[compose methodForSelector:showSEL])(compose,showSEL);
                MPLLog(@"[MessagesPls] SUCCESS: Messages accepted %@",name);
            } else {
                MPLLog(@"[MessagesPls] ALL INSERT METHODS FAILED for %@; check recipient type and Messages compose state",name);
            }
        }
    }
}
static void MPLOpenFiles(id sender) {
    UIViewController *presenter=nil;
    if([sender isKindOfClass:UIView.class]){
        UIResponder *responder=(UIResponder *)sender;
        while(responder && ![responder isKindOfClass:UIViewController.class]) responder=responder.nextResponder;
        presenter=(UIViewController *)responder;
    }
    if(!presenter) presenter=MPLCurrentComposeController();
    if(!presenter){ MPLLog(@"[MessagesPls] no presenter found"); return; }
    [MPLFilesPicker presentFromViewController:presenter completion:^(NSArray<NSURL *> *urls){
        if(!urls.count) return;
        // Wait for the picker/menu dismissal to finish; inserting while a
        // modal is still on screen gets silently dropped by Messages.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.45*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            MPLInsertFiles(urls);
        });
    }];
}

@interface MPLFilesActionTarget : NSObject
- (void)openFiles:(id)sender;
@end
@implementation MPLFilesActionTarget
- (void)openFiles:(id)sender { MPLOpenFiles(sender); }
@end

static void MPLAddFilesButtonToMenuObject(id menuObject) {
    MPLLog(@"[MessagesPls] send menu appeared object=%@ class=%@", menuObject, NSStringFromClass(object_getClass(menuObject)));
    if (![menuObject isKindOfClass:UIViewController.class]) {
        MPLLog(@"[MessagesPls] send menu argument is not a UIViewController");
        return;
    }
    UIViewController *menuController=(UIViewController *)menuObject;
    UIView *menuView=menuController.view;
    if (!menuView) { MPLLog(@"[MessagesPls] send menu controller has no view"); return; }
    UIButton *button=(UIButton *)objc_getAssociatedObject(menuController,MPLFilesButtonKey);
    if (!button) {
        button=[UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:@"＋ Files" forState:UIControlStateNormal];
        button.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        button.backgroundColor=[UIColor secondarySystemBackgroundColor];
        button.layer.cornerRadius=12;
        MPLFilesActionTarget *target=[MPLFilesActionTarget new];
        [button addTarget:target action:@selector(openFiles:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(menuController,@selector(openFiles:),target,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [menuView addSubview:button];
        objc_setAssociatedObject(menuController,MPLFilesButtonKey,button,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        MPLLog(@"[MessagesPls] Files overlay attached to send menu controller %@",NSStringFromClass(object_getClass(menuController)));
    }
    CGFloat h=48, inset=12;
    button.frame=CGRectMake(inset,MAX(0,menuView.bounds.size.height-h-inset),menuView.bounds.size.width-inset*2,h);
    button.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleTopMargin;
}

%hook CKSMSComposeController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    MPLActiveComposeController = (UIViewController *)self;
    MPLLog(@"[MessagesPls] active compose controller captured %@ view=%@",NSStringFromClass(object_getClass(self)),((UIViewController *)self).view);
}
%end

%hook CKChatInputController
- (void)sendMenuDidAppear:(id)menuController presentationStyle:(NSInteger)style {
    %orig;
    MPLLog(@"[MessagesPls] CKChatInputController sendMenuDidAppear style=%ld",(long)style);
    dispatch_async(dispatch_get_main_queue(), ^{ MPLAddFilesButtonToMenuObject(menuController); });
}
%end

%hook CKAppMenuViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIButton *button=(UIButton *)objc_getAssociatedObject(self,MPLFilesButtonKey);
    if(!button){
        button=[UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:@"＋ Files" forState:UIControlStateNormal];
        button.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        button.backgroundColor=[UIColor secondarySystemBackgroundColor];
        button.layer.cornerRadius=12;
        [button addTarget:self action:@selector(mpl_openFiles:) forControlEvents:UIControlEventTouchUpInside];
        [((UIViewController *)self).view addSubview:button];
        objc_setAssociatedObject(self,MPLFilesButtonKey,button,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        MPLLog(@"[MessagesPls] Files action added to app menu");
    }
    CGFloat h=48, inset=12;
    UIView *menuView=((UIViewController *)self).view;
    button.frame=CGRectMake(inset,MAX(0,menuView.bounds.size.height-h-inset),menuView.bounds.size.width-inset*2,h);
    button.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleTopMargin;
}
%new
- (void)mpl_openFiles:(id)sender { MPLOpenFiles(sender); }
%end

%hook CKChatController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    MPLActiveChatController = self;
    MPLLog(@"[MessagesPls] active chat controller captured %@",NSStringFromClass(object_getClass(self)));
}
%end

%ctor {
    @autoreleasepool { MPLLog(@"[MessagesPls] Files attachment build loaded"); }
}

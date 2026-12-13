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

static void MPLInsertFiles(NSArray<NSURL *> *urls) {
    UIViewController *compose=MPLCurrentComposeController();
    MPLLog(@"[MessagesPls] insert request count=%lu compose=%@ class=%@",(unsigned long)urls.count,compose,compose ? NSStringFromClass(object_getClass(compose)) : @"nil");
    if(!compose){ MPLLog(@"[MessagesPls] ERROR: CKSMSComposeController not found in active controller or window hierarchy"); return; }
    SEL selector=NSSelectorFromString(@"insertAttachmentWithURL:andDescription:");
    Method method=class_getInstanceMethod(object_getClass(compose),selector);
    if(![compose respondsToSelector:selector]){ MPLLog(@"[MessagesPls] ERROR: attachment selector unavailable on %@",NSStringFromClass(object_getClass(compose))); return; }
    if(method) MPLLog(@"[MessagesPls] attachment method encoding=%s",method_getTypeEncoding(method));
    for(NSURL *url in urls){
        BOOL scoped=[url startAccessingSecurityScopedResource];
        NSError *copyError=nil;
        NSString *tempDir=[NSTemporaryDirectory() stringByAppendingPathComponent:@"MessagesPls"];
        [[NSFileManager defaultManager] createDirectoryAtPath:tempDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *destination=[tempDir stringByAppendingPathComponent:url.lastPathComponent ?: @"attachment"];
        [[NSFileManager defaultManager] removeItemAtPath:destination error:nil];
        BOOL copied=[[NSFileManager defaultManager] copyItemAtURL:url toURL:[NSURL fileURLWithPath:destination] error:&copyError];
        if(scoped) [url stopAccessingSecurityScopedResource];
        if(!copied){ MPLLog(@"[MessagesPls] copy failed %@: %@",url,copyError); continue; }
        NSURL *localURL=[NSURL fileURLWithPath:destination];
        BOOL inserted=((BOOL(*)(id,SEL,NSURL *,NSString *))[compose methodForSelector:selector])(compose,selector,localURL,url.lastPathComponent);
        MPLLog(@"[MessagesPls] insertAttachmentWithURL %@ returned=%d",url.lastPathComponent,inserted);
        if (!inserted) MPLLog(@"[MessagesPls] Messages rejected attachment %@; checking insertData fallback is not attempted",url.lastPathComponent);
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
        if(urls.count) MPLInsertFiles(urls);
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

%ctor {
    @autoreleasepool { MPLLog(@"[MessagesPls] Files attachment build loaded"); }
}

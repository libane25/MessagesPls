#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <stdlib.h>
#import <stdio.h>
#import <stdarg.h>
#import "FilesPicker.h"

static const void *MPLFilesButtonKey = &MPLFilesButtonKey;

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
    if ([NSStringFromClass(object_getClass(vc)) isEqualToString:@"CKSMSComposeController"]) return vc;
    UIViewController *found=MPLFindComposeController(vc.presentedViewController);
    if(found) return found;
    for(UIViewController *child in vc.childViewControllers){ found=MPLFindComposeController(child); if(found) return found; }
    return nil;
}

static UIViewController *MPLCurrentComposeController(void) {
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
    if(!compose){ MPLLog(@"[MessagesPls] ERROR: CKSMSComposeController not found"); return; }
    SEL selector=NSSelectorFromString(@"insertAttachmentWithURL:andDescription:");
    if(![compose respondsToSelector:selector]){ MPLLog(@"[MessagesPls] ERROR: attachment selector unavailable"); return; }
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
        BOOL inserted=((BOOL(*)(id,SEL,id,id))[compose methodForSelector:selector])(compose,selector,localURL,url.lastPathComponent);
        MPLLog(@"[MessagesPls] insert %@ result=%d",url.lastPathComponent,inserted);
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
    UIView *menuView=((UIViewController *)self).view;\n    button.frame=CGRectMake(inset,MAX(0,menuView.bounds.size.height-h-inset),menuView.bounds.size.width-inset*2,h);
    button.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleTopMargin;
}
%new
- (void)mpl_openFiles:(id)sender { MPLOpenFiles(sender); }
%end

%ctor {
    @autoreleasepool { MPLLog(@"[MessagesPls] Files attachment build loaded"); }
}

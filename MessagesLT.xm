#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>

// MessagesLT: rootless revival of the original MessagesPls tweak, plus
// MessagesXI-style options. Every extra feature is off by default and
// guarded so missing private APIs cannot crash Messages.

static NSDictionary *MLTPrefs = nil;
static BOOL MLTAllowMarkRead = NO;
static const void *MLTButtonKey = &MLTButtonKey;
static const void *MLTOrigLayoutKey = &MLTOrigLayoutKey;

static void MLTReloadPrefs(void) {
    NSDictionary *prefs = nil;
    for (NSString *path in @[
        @"/var/jb/var/mobile/Library/Preferences/com.libane25.messageslt.plist",
        @"/var/mobile/Library/Preferences/com.libane25.messageslt.plist",
    ]) {
        prefs = [NSDictionary dictionaryWithContentsOfFile:path];
        if (prefs) break;
    }
    MLTPrefs = prefs ?: @{};
}

static void MLTPrefsChanged(CFNotificationCenterRef center, void *observer,
                            CFStringRef name, const void *object,
                            CFDictionaryRef userInfo) {
    MLTReloadPrefs();
}

static BOOL MLTBool(NSString *key, BOOL def) {
    NSNumber *v = MLTPrefs[key];
    return v ? v.boolValue : def;
}
static BOOL MLTEnabled(void) { return MLTBool(@"enabled", YES); }
static double MLTTrimLimit(void) {
    NSNumber *v = MLTPrefs[@"trimLimitSeconds"];
    return v ? v.doubleValue : 0;
}
static BOOL MLTManualRead(void) { return MLTEnabled() && MLTBool(@"manualRead", NO); }
static BOOL MLTHideTyping(void) { return MLTEnabled() && MLTBool(@"hideTyping", NO); }

// ---- Snap back to conversation list ----
static void MLTPopNavControllers(UIViewController *vc, BOOL animated) {
    if (!vc) return;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)vc;
        if (nav.viewControllers.count > 1) {
            [nav popToRootViewControllerAnimated:animated];
        }
    }
    for (UIViewController *child in vc.childViewControllers) {
        MLTPopNavControllers(child, animated);
    }
    if (vc.presentedViewController) {
        MLTPopNavControllers(vc.presentedViewController, animated);
    }
}

static void MLTSnapBack(void) {
    if (!MLTEnabled() || !MLTBool(@"snapBack", NO)) return;
    BOOL animated = MLTBool(@"snapBackAnimated", NO);
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIWindow *window in UIApplication.sharedApplication.windows) {
            MLTPopNavControllers(window.rootViewController, animated);
        }
    });
}

// ---- Unread indicator colour (best-effort) ----
static UIColor *MLTUnreadColor(void) {
    NSString *name = MLTPrefs[@"unreadColor"];
    if (MLTBool(@"manualRead", NO)) {
        NSString *manual = MLTPrefs[@"manualUnreadColor"];
        if ([manual isKindOfClass:[NSString class]] &&
            ![manual isEqualToString:@"default"]) name = manual;
    }
    if (![name isKindOfClass:[NSString class]]) return nil;
    if ([name isEqualToString:@"blue"]) return UIColor.systemBlueColor;
    if ([name isEqualToString:@"red"]) return UIColor.systemRedColor;
    if ([name isEqualToString:@"green"]) return UIColor.systemGreenColor;
    if ([name isEqualToString:@"purple"]) return UIColor.systemPurpleColor;
    if ([name isEqualToString:@"orange"]) return UIColor.systemOrangeColor;
    return nil; // "default"
}

static void MLTApplyUnreadColor(id view) {
    UIColor *color = MLTUnreadColor();
    if (!color || !MLTEnabled()) return;
    if ([view isKindOfClass:[UIView class]]) {
        ((UIView *)view).tintColor = color;
        ((UIView *)view).backgroundColor = color;
    }
}

// Swizzle layoutSubviews on candidate unread-indicator classes if they
// exist on this iOS version; absent classes are simply skipped.
static void MLTUnreadLayoutSubviews(id self_, SEL _cmd) {
    NSValue *v = objc_getAssociatedObject([self_ class], MLTOrigLayoutKey);
    if (!v) v = objc_getAssociatedObject(object_getClass(self_), MLTOrigLayoutKey);
    IMP origIMP = v ? (IMP)[v pointerValue] : NULL;
    if (origIMP && origIMP != (IMP)MLTUnreadLayoutSubviews) {
        ((void (*)(id, SEL))origIMP)(self_, _cmd);
    }
    MLTApplyUnreadColor(self_);
}

static void MLTInstallUnreadColorHooks(void) {
    NSArray<NSString *> *candidates = @[
        @"CKUnreadIndicatorView",
        @"CKConversationListUnreadIndicatorView",
        @"CKUnreadDotView",
        @"CKConversationListCellUnreadIndicatorView",
    ];
    for (NSString *name in candidates) {
        Class cls = NSClassFromString(name);
        if (!cls) continue;
        SEL sel = @selector(layoutSubviews);
        Method orig = class_getInstanceMethod(cls, sel);
        if (!orig) continue;
        IMP origIMP = method_getImplementation(orig);
        objc_setAssociatedObject(cls, MLTOrigLayoutKey,
                                 [NSValue valueWithPointer:(void *)origIMP],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        method_setImplementation(orig, (IMP)MLTUnreadLayoutSubviews);
        NSLog(@"[MessagesLT] unread colour hook on %@", name);
    }
}

@interface CKConversation
+ (double)_sms_maxTrimDurationForMediaType:(int)arg1;
+ (double)_iMessage_maxTrimDurationForMediaType:(int)arg1;
- (double)maxTrimDurationForMediaType:(int)arg1;
- (BOOL)isGroupConversation;
- (void)markAllMessagesAsRead;
@end

static BOOL MLTIsGroup(id conversation) {
    if (conversation && [conversation respondsToSelector:@selector(isGroupConversation)]) {
        return [conversation isGroupConversation];
    }
    return NO;
}
static BOOL MLTShouldBlockMarkRead(id conversation) {
    if (!MLTManualRead() || MLTAllowMarkRead) return NO;
    if (MLTBool(@"autoReadGroupChats", NO) && MLTIsGroup(conversation)) return NO;
    return YES;
}
static void MLTMarkConversationRead(id conversation) {
    if (conversation && [conversation respondsToSelector:@selector(markAllMessagesAsRead)]) {
        MLTAllowMarkRead = YES;
        [conversation markAllMessagesAsRead];
        MLTAllowMarkRead = NO;
    }
}
static id MLTConversationOf(id chatController) {
    SEL sel = NSSelectorFromString(@"conversation");
    if (chatController && [chatController respondsToSelector:sel]) {
        return ((id (*)(id, SEL))[chatController methodForSelector:sel])(chatController, sel);
    }
    return nil;
}

%hook CKConversation

+ (double)_sms_maxTrimDurationForMediaType:(int)arg1 {
    if (!MLTEnabled()) return %orig;
    double limit = MLTTrimLimit();
    if (limit > 0) return limit;
    return [%c(CKConversation) _iMessage_maxTrimDurationForMediaType:0];
}

+ (double)_iMessage_maxTrimDurationForMediaType:(int)arg1 {
    if (!MLTEnabled()) return %orig;
    double limit = MLTTrimLimit();
    if (limit > 0) return limit;
    return %orig(0);
}

- (double)maxTrimDurationForMediaType:(int)arg1 {
    if (!MLTEnabled()) return %orig;
    double limit = MLTTrimLimit();
    if (limit > 0) return limit;
    return %orig(0);
}

// Manual read: opening a conversation no longer marks it read.
- (void)markAllMessagesAsRead {
    if (MLTShouldBlockMarkRead(self)) return;
    %orig;
}

// Hide typing indicator: never report local typing.
- (void)setLocalUserIsTyping:(BOOL)typing {
    if (typing && MLTEnabled() && MLTBool(@"readOnTyping", NO)) {
        MLTMarkConversationRead(self);
    }
    if (MLTHideTyping() && typing) { %orig(NO); return; }
    %orig;
}

%end

%ctor {
    @autoreleasepool {
        MLTReloadPrefs();
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), NULL,
            MLTPrefsChanged,
            CFSTR("com.libane25.messageslt/prefsChanged"),
            NULL, CFNotificationSuspensionBehaviorCoalesce);
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) { MLTSnapBack(); }];
        MLTInstallUnreadColorHooks();
        NSLog(@"[MessagesLT] loaded");
    }
}

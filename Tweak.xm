#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static void MPLDumpMethods(Class cls, BOOL classMethods) {
    if (!cls) return;
    Class target = classMethods ? object_getClass(cls) : cls;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(target, &count);
    NSLog(@"[MessagesPls][probe] %@ %@ methods=%u",
          classMethods ? @"+" : @"-", NSStringFromClass(cls), count);
    for (unsigned int i = 0; i < count; i++) {
        SEL selector = method_getName(methods[i]);
        const char *types = method_getTypeEncoding(methods[i]);
        NSLog(@"[MessagesPls][probe] %@ %@ %s",
              classMethods ? @"+" : @"-", NSStringFromClass(cls),
              sel_getName(selector));
        if (types) {
            NSLog(@"[MessagesPls][probe]   encoding=%s", types);
        }
    }
    free(methods);
}

static void MPLRunRuntimeProbe(void) {
    // These are investigation targets, not assumed integration points.
    // The device's own runtime is authoritative for iOS 17.0.
    NSArray<NSString *> *names = @[
        @"CKAppMenuDataSource",
        @"CKAppMenuItem",
        @"CKAppMenuViewController",
        @"CKAppMenuCollectionViewCell",
        @"CKEntryViewPlusButton",
        @"CKEntryViewButton",
        @"CKSMSComposeController",
        @"CKChatController",
        @"CKChatInputController",
        @"CKConversation"
    ];

    for (NSString *name in names) {
        Class cls = NSClassFromString(name);
        if (!cls) {
            NSLog(@"[MessagesPls][probe] class missing: %@", name);
            continue;
        }
        MPLDumpMethods(cls, NO);
        if ([name isEqualToString:@"CKAppMenuItem"] ||
            [name isEqualToString:@"CKSMSComposeController"]) {
            MPLDumpMethods(cls, YES);
        }
    }
}

%ctor {
    @autoreleasepool {
        NSLog(@"[MessagesPls] experimental rootless build loaded");
        // Run after UIKit has finished launching, when ChatKit is initialized.
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetLocalCenter(),
            NULL,
            (CFNotificationCallback)^(CFNotificationCenterRef center,
                                      void *observer,
                                      CFStringRef name,
                                      const void *object,
                                      CFDictionaryRef userInfo) {
                MPLRunRuntimeProbe();
                CFNotificationCenterRemoveObserver(
                    CFNotificationCenterGetLocalCenter(), NULL,
                    CFSTR("UIApplicationDidFinishLaunchingNotification"), NULL);
            },
            CFSTR("UIApplicationDidFinishLaunchingNotification"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}

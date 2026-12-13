#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>

// MessagesLT: rootless revival of the original MessagesPls tweak.
// SMS media trim limit matches the iMessage limit (or a custom limit
// from Settings > MessagesLT).

static NSDictionary *MLTPrefs = nil;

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

static BOOL MLTEnabled(void) {
    NSNumber *v = MLTPrefs[@"enabled"];
    return v ? v.boolValue : YES;
}

// Seconds; 0 = match iMessage limit (original behaviour).
static double MLTTrimLimit(void) {
    NSNumber *v = MLTPrefs[@"trimLimitSeconds"];
    return v ? v.doubleValue : 0;
}

@interface CKConversation
+ (double)_sms_maxTrimDurationForMediaType:(int)arg1;
+ (double)_iMessage_maxTrimDurationForMediaType:(int)arg1;
- (double)maxTrimDurationForMediaType:(int)arg1;
@end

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

%end

%ctor {
    @autoreleasepool {
        MLTReloadPrefs();
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), NULL,
            MLTPrefsChanged,
            CFSTR("com.libane25.messageslt/prefsChanged"),
            NULL, CFNotificationSuspensionBehaviorCoalesce);
        NSLog(@"[MessagesLT] loaded");
    }
}

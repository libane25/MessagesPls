#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdlib.h>
#import <stdio.h>
#import <stdarg.h>

static void MPLLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    MPLLog(@"%@", message);
    NSString *directory = @"/var/mobile/Library/Logs";
    NSString *path = [directory stringByAppendingPathComponent:@"MessagesPls.log"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    FILE *file = fopen(path.fileSystemRepresentation, "a");
    if (file) {
        NSString *line = [NSString stringWithFormat:@"%@ %@\\n", [NSDate date], message];
        fputs(line.UTF8String, file);
        fflush(file);
        fclose(file);
    }
}

static void MPLDumpMethods(Class cls, BOOL classMethods) {
    if (!cls) return;
    Class target = classMethods ? object_getClass(cls) : cls;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(target, &count);
    MPLLog(@"[MessagesPls][probe] %@ %@ methods=%u",
          classMethods ? @"+" : @"-", NSStringFromClass(cls), count);
    for (unsigned int i = 0; i < count; i++) {
        SEL selector = method_getName(methods[i]);
        const char *types = method_getTypeEncoding(methods[i]);
        MPLLog(@"[MessagesPls][probe] %@ %@ %s encoding=%s",
              classMethods ? @"+" : @"-", NSStringFromClass(cls),
              sel_getName(selector), types ?: "(null)");
    }
    free(methods);
}

static void MPLRunRuntimeProbe(void) {
    // Investigation targets only; the target device's runtime is authoritative.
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
            MPLLog(@"[MessagesPls][probe] class missing: %@", name);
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
        MPLLog(@"[MessagesPls] experimental rootless build loaded");
        __block id observer = nil;
        observer = [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *notification) {
            MPLRunRuntimeProbe();
            if (observer) {
                [[NSNotificationCenter defaultCenter] removeObserver:observer];
                observer = nil;
            }
        }];
    }
}

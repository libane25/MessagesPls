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

    NSLog(@"%@", message);
    NSString *directory = @"/var/mobile/Library/Logs";
    NSString *path = [directory stringByAppendingPathComponent:@"MessagesPls.log"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    FILE *file = fopen(path.fileSystemRepresentation, "a");
    if (file) {
        NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], message];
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


static void MPLDescribeObject(id object, NSString *tag) {
    if (!object) {
        MPLLog(@"[MessagesPls][menu] %@ = nil", tag);
        return;
    }
    Class cls = object_getClass(object);
    MPLLog(@"[MessagesPls][menu] %@ class=%@ description=%@", tag,
           NSStringFromClass(cls), object);
    unsigned int count = 0;
    objc_property_t *properties = class_copyPropertyList(cls, &count);
    for (unsigned int i = 0; i < count && i < 40; i++) {
        const char *name = property_getName(properties[i]);
        const char *attrs = property_getAttributes(properties[i]);
        MPLLog(@"[MessagesPls][menu] %@ property=%s attrs=%s", tag,
               name ?: "?", attrs ?: "?");
    }
    free(properties);
    unsigned int ivarCount = 0;
    Ivar *ivars = class_copyIvarList(cls, &ivarCount);
    for (unsigned int i = 0; i < ivarCount && i < 40; i++) {
        const char *name = ivar_getName(ivars[i]);
        const char *type = ivar_getTypeEncoding(ivars[i]);
        MPLLog(@"[MessagesPls][menu] %@ ivar=%s type=%s", tag,
               name ?: "?", type ?: "?");
    }
    free(ivars);
}

%hook CKAppMenuViewController
- (NSArray *)menuItems {
    NSArray *items = %orig;
    static BOOL logged = NO;
    if (!logged) {
        logged = YES;
        MPLLog(@"[MessagesPls][menu] menuItems count=%lu", (unsigned long)items.count);
        [items enumerateObjectsUsingBlock:^(id item, NSUInteger idx, BOOL *stop) {
            MPLDescribeObject(item, [NSString stringWithFormat:@"item[%lu]", (unsigned long)idx]);
        }];
        MPLDescribeObject([(id)self dataSource], @"menu.dataSource");
        MPLDescribeObject([(id)self delegate], @"menu.delegate");
    }
    return items;
}
%end

%hook CKChatInputController
- (void)appMenuViewController:(id)controller didSelectMenuItem:(id)item {
    MPLLog(@"[MessagesPls][menu] didSelectMenuItem controller=%@ item=%@",
           NSStringFromClass(object_getClass(controller)), item);
    MPLDescribeObject(item, @"selectedItem");
    %orig;
}
%end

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

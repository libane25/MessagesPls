#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <substrate.h>

// MessagesPls source reconstruction.
//
// NOTE: The original binary's three CKConversation hooks were identified by
// symbol/string analysis and ARM64 inspection. Their exact ABI and original
// IMP chaining must be confirmed against iOS 17.0 runtime headers/disassembly
// before enabling hooks here. This file intentionally does not install guessed
// hooks that could crash SpringBoard or Messages.

%ctor {
    @autoreleasepool {
        NSLog(@"[MessagesPls] experimental source build loaded");
    }
}

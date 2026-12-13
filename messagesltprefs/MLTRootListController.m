#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface MLTRootListController : PSListController
@end

@implementation MLTRootListController
- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}
@end

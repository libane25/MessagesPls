#import <UIKit/UIKit.h>
#import <spawn.h>
#import <sys/wait.h>

@interface CCUIToggleModule : NSObject
@property (nonatomic, assign, getter=isSelected) BOOL selected;
- (UIImage *)iconGlyph;
- (UIColor *)selectedColor;
@end

static void WARunHelperSync(NSString *cmd) {
    pid_t pid = 0;
    const char *path = "/var/jb/usr/bin/wardhere-adblock-helper";
    char *argv[] = {(char *)path, (char *)[cmd UTF8String], NULL};
    if (posix_spawn(&pid, path, NULL, NULL, argv, NULL) == 0) {
        int status = 0;
        waitpid(pid, &status, 0);
    }
}

static BOOL WAIsOn(void) {
    NSString *hosts = [NSString stringWithContentsOfFile:@"/var/jb/etc/hosts"
                                                encoding:NSUTF8StringEncoding error:nil];
    return hosts && [hosts containsString:@"WardhereAdBlock"];
}

@interface WAControlCenterModule : CCUIToggleModule
@end

@implementation WAControlCenterModule

- (UIImage *)iconGlyph {
    UIImageSymbolConfiguration *cfg =
        [UIImageSymbolConfiguration configurationWithPointSize:28 weight:UIImageSymbolWeightSemibold];
    return [UIImage systemImageNamed:@"shield.fill" withConfiguration:cfg];
}

- (UIColor *)selectedColor {
    return [UIColor colorWithRed:0.13 green:0.77 blue:0.37 alpha:1.0];
}

- (BOOL)isSelected {
    return WAIsOn();
}

- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        WARunHelperSync(selected ? @"on" : @"off");
    });
}
@end

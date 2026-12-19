#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <spawn.h>
#import <sys/wait.h>

// WardhereAdBlock 1.3.0 prefs - deliberately simple specifiers.
// v1.2.x bugs fixed:
// - Level row no longer uses PSListItemsController/PSLinkListCell (that
//   crashed Settings on tap: it expects a defaults domain we don't have).
//   Level is a plain button row opening an action sheet we control.
// - Button taps handled in didSelectRowAtIndexPath, not specifier->action
//   (Update button silently did nothing in v1.3.0).
// - Update/level show a progress alert immediately, then a result alert
//   with the helper output or the exact failure. No silent no-ops.
// - Count falls back to the bundled level size if count.txt is missing
//   (v1.3.0 showed "-" in the header).
// - No whitelist at all (Wardhere's choice): he picks level + on/off,
//   and toggles off if an app breaks. Installs OFF.

static NSString *WADir = @"/var/jb/Library/WardhereAdBlock";

static NSString *WAReadFile(NSString *name) {
    NSString *s = [NSString stringWithContentsOfFile:[WADir stringByAppendingPathComponent:name]
                                            encoding:NSUTF8StringEncoding error:nil];
    if (!s) return @"";
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *WARunHelper(NSArray<NSString *> *args, int *exitCode) {
    if (exitCode) *exitCode = -1;
    int pipefd[2];
    if (pipe(pipefd) != 0) return @"Could not create pipe to helper.";
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDOUT_FILENO);
    posix_spawn_file_actions_adddup2(&actions, pipefd[1], STDERR_FILENO);
    posix_spawn_file_actions_addclose(&actions, pipefd[0]);
    NSMutableArray *all = [NSMutableArray arrayWithObject:@"/var/jb/usr/bin/wardhere-adblock-helper"];
    [all addObjectsFromArray:args];
    char **argv = calloc(all.count + 1, sizeof(char *));
    for (NSUInteger i = 0; i < all.count; i++) argv[i] = (char *)[all[i] UTF8String];
    char *envp[] = {(char *)"PATH=/var/jb/usr/bin:/var/jb/bin:/usr/bin:/bin:/usr/sbin:/sbin", NULL};
    pid_t pid = 0;
    int rc = posix_spawn(&pid, "/var/jb/usr/bin/wardhere-adblock-helper", &actions, NULL, argv, envp);
    free(argv);
    posix_spawn_file_actions_destroy(&actions);
    close(pipefd[1]);
    if (rc != 0) { close(pipefd[0]); return [NSString stringWithFormat:@"Could not start helper (error %d). Reinstall the tweak.", rc]; }
    NSMutableData *data = [NSMutableData data];
    char buf[4096];
    ssize_t n;
    while ((n = read(pipefd[0], buf, sizeof(buf))) > 0) [data appendBytes:buf length:n];
    close(pipefd[0]);
    int status = 0;
    waitpid(pid, &status, 0);
    if (exitCode) *exitCode = WIFEXITED(status) ? WEXITSTATUS(status) : -2;
    NSString *out = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return out ?: @"";
}

@interface WARootListController : PSListController
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, assign) BOOL busy;
@end

@implementation WARootListController

- (UIColor *)accent { return [UIColor colorWithRed:0.13 green:0.77 blue:0.37 alpha:1.0]; }
- (BOOL)isOn { return [WAReadFile(@"state.txt") isEqualToString:@"on"]; }
- (NSString *)level {
    NSString *lv = WAReadFile(@"level.txt");
    NSArray *valid = @[@"light", @"normal", @"pro", @"pro++", @"ultimate"];
    return [valid containsObject:lv] ? lv : @"pro++";
}
- (NSString *)levelTitle:(NSString *)lv {
    NSDictionary *t = @{@"light": @"Light", @"normal": @"Normal", @"pro": @"Pro",
                        @"pro++": @"Pro++", @"ultimate": @"Ultimate"};
    return t[lv] ?: @"Pro++";
}
- (NSString *)count {
    NSString *c = WAReadFile(@"count.txt");
    if (c.length && [c integerValue] > 0) return c;
    // Fallback so header never shows "-": bundled sizes per level.
    NSDictionary *sizes = @{@"light": @"~160000", @"normal": @"~220000", @"pro": @"~220000",
                            @"pro++": @"220000", @"ultimate": @"~220000"};
    return sizes[[self level]] ?: @"220000";
}

- (UIView *)headerView {
    CGFloat w = [UIScreen mainScreen].bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 168)];
    CAGradientLayer *grad = [CAGradientLayer layer];
    grad.frame = header.bounds;
    grad.colors = @[(id)[UIColor colorWithRed:0.02 green:0.10 blue:0.06 alpha:1].CGColor,
                    (id)[UIColor colorWithRed:0.05 green:0.28 blue:0.16 alpha:1].CGColor];
    grad.startPoint = CGPointMake(0, 0);
    grad.endPoint = CGPointMake(1, 1);
    [header.layer addSublayer:grad];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"shield.fill"]];
    icon.tintColor = [self accent];
    icon.frame = CGRectMake(24, 34, 52, 52);
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [header addSubview:icon];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(90, 38, w - 114, 34)];
    title.text = @"WardhereAdBlock";
    title.font = [UIFont systemFontOfSize:27 weight:UIFontWeightBold];
    title.textColor = UIColor.whiteColor;
    [header addSubview:title];
    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(90, 72, w - 114, 22)];
    sub.text = @"Local adblock - no remote DNS, no whitelist";
    sub.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    sub.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    [header addSubview:sub];
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 112, w - 48, 26)];
    self.statusLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [header addSubview:self.statusLabel];
    self.detailLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 138, w - 48, 20)];
    self.detailLabel.font = [UIFont systemFontOfSize:13];
    self.detailLabel.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    [header addSubview:self.detailLabel];
    return header;
}

- (void)refreshHeader {
    BOOL on = [self isOn];
    self.statusLabel.text = on ? @"●  Blocking ON" : @"○  Blocking OFF";
    self.statusLabel.textColor = on ? [self accent] : [UIColor colorWithWhite:1 alpha:0.6];
    self.detailLabel.text = [NSString stringWithFormat:@"Level %@ - %@ domains blocked locally",
                             [self levelTitle:[self level]], [self count]];
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];

        PSSpecifier *group1 = [PSSpecifier preferenceSpecifierNamed:@"Protection"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group1 setProperty:@"You are in control: pick a level, then turn Enabled on. No whitelist - everything in the list is blocked. If an app breaks, toggle off here or in Control Center." forKey:@"footerText"];
        [specs addObject:group1];

        PSSpecifier *level = [PSSpecifier preferenceSpecifierNamed:@"HaGeZi Level"
            target:self set:nil get:@selector(getLevelTitle:) detail:nil cell:PSButtonCell edit:nil];
        [level setProperty:@"wa_level" forKey:@"key"];
        [specs addObject:level];

        PSSpecifier *enabled = [PSSpecifier preferenceSpecifierNamed:@"Enabled"
            target:self set:@selector(setEnabled:specifier:) get:@selector(getEnabled:)
            detail:nil cell:PSSwitchCell edit:nil];
        [enabled setProperty:@"wa_enabled" forKey:@"key"];
        [specs addObject:enabled];

        PSSpecifier *group2 = [PSSpecifier preferenceSpecifierNamed:@"List"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group2 setProperty:@"Update downloads the fresh HaGeZi list for your level and rebuilds locally. It shows progress and the result - if it fails, it says why. After toggling, close and reopen apps." forKey:@"footerText"];
        [specs addObject:group2];

        PSSpecifier *update = [PSSpecifier preferenceSpecifierNamed:@"Update Blocklist Now"
            target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
        [update setProperty:@"wa_update" forKey:@"key"];
        [specs addObject:update];

        PSSpecifier *group3 = [PSSpecifier preferenceSpecifierNamed:@"Notes"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group3 setProperty:@"WardhereAdBlock 1.3.0. Installs OFF, never turns itself on. Strongest domains first (supplement + HaGeZi Light popular tier + your level), one domain per line, capped at 220k so iOS DNS stays alive. Delete any HaGeZi DNS profile in Settings > General > VPN & Device Management, otherwise remote DNS is still used." forKey:@"footerText"];
        [specs addObject:group3];

        _specifiers = [specs copy];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"WardhereAdBlock";
    UITableView *table = nil;
    if ([self respondsToSelector:@selector(table)]) table = [self performSelector:@selector(table)];
    if (table) {
        table.tableHeaderView = [self headerView];
        table.tintColor = [self accent];
    }
    [self refreshHeader];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshHeader];
    [self reloadSpecifiers];
}

- (id)getEnabled:(PSSpecifier *)specifier { return @([self isOn]); }
- (id)getLevelTitle:(PSSpecifier *)specifier {
    return [NSString stringWithFormat:@"%@  >", [self levelTitle:[self level]]];
}
- (void)setEnabled:(id)value specifier:(PSSpecifier *)specifier {
    BOOL on = [value boolValue];
    int code = 0;
    NSString *out = WARunHelper(@[on ? @"on" : @"off"], &code);
    [self refreshHeader];
    [self reloadSpecifiers];
    if (code != 0) [self showResult:out.length ? out : @"Toggle failed. Reinstall the tweak."];
}

// Bulletproof tap handling for our two button rows.
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
    NSString *key = [spec propertyForKey:@"key"];
    if ([key isEqualToString:@"wa_level"]) [self showLevelPicker];
    else if ([key isEqualToString:@"wa_update"]) [self runLongHelper:@[@"update"] title:@"Updating blocklist..."];
}

- (void)showLevelPicker {
    if (self.busy) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"HaGeZi Level"
        message:@"Pick a level. It downloads and rebuilds, then you turn Enabled on. No whitelist."
        preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *levels = @[@[@"light", @"Light (~160k, safest)"],
                        @[@"normal", @"Normal (220k)"],
                        @[@"pro", @"Pro (220k)"],
                        @[@"pro++", @"Pro++ (220k, recommended)"],
                        @[@"ultimate", @"Ultimate (220k, most aggressive)"]];
    for (NSArray *pair in levels) {
        NSString *lv = pair[0];
        NSString *title = [lv isEqualToString:[self level]]
            ? [NSString stringWithFormat:@"%@  (current)", pair[1]] : pair[1];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *a) {
                [self runLongHelper:@[@"level", lv]
                              title:[NSString stringWithFormat:@"Switching to %@...", [self levelTitle:lv]]];
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runLongHelper:(NSArray *)args title:(NSString *)title {
    if (self.busy) return;
    self.busy = YES;
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:title
        message:@"Downloading and rebuilding locally. This can take a minute. Do not close Settings."
        preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:progress animated:YES completion:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int code = 0;
        NSString *out = WARunHelper(args, &code);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            [progress dismissViewControllerAnimated:YES completion:^{
                [self refreshHeader];
                [self reloadSpecifiers];
                NSString *msg = out.length ? out
                    : (code == 0 ? @"Done. Turn Enabled on when ready."
                                 : [NSString stringWithFormat:@"Failed (code %d). Check internet and try again.", code]);
                [self showResult:msg];
            }];
        });
    });
}

- (void)showResult:(NSString *)msg {
    if (msg.length > 700) msg = [[msg substringToIndex:700] stringByAppendingString:@"..."];
    UIAlertController *done = [UIAlertController alertControllerWithTitle:@"WardhereAdBlock"
        message:msg preferredStyle:UIAlertControllerStyleAlert];
    [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self;
    while (top.presentedViewController) top = top.presentedViewController;
    if (top.view.window) [top presentViewController:done animated:YES completion:nil];
}
@end

#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <spawn.h>
#import <sys/wait.h>

// v1.2.1 fixes:
// - Installs OFF. Wardhere chooses a level, then turns Enabled on manually.
// - Status reads state/level/count files directly (fast, no helper spawn,
//   no scanning a multi-MB hosts file on the main thread).
// - Enabled switch runs helper synchronously so it cannot bounce back
//   before the state file is written (v1.2.0 switch bug).
// - Level change presents no alert during the list pop transition
//   (v1.2.0 Settings crash); runs async, reports afterwards.

static NSString *WADir = @"/var/jb/Library/WardhereAdBlock";

static NSString *WAReadFile(NSString *name) {
    NSString *s = [NSString stringWithContentsOfFile:[WADir stringByAppendingPathComponent:name]
                                            encoding:NSUTF8StringEncoding error:nil];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
}

static NSString *WARunHelper(NSArray<NSString *> *args) {
    int pipefd[2];
    if (pipe(pipefd) != 0) return @"";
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
    if (rc != 0) { close(pipefd[0]); return @""; }
    NSMutableData *data = [NSMutableData data];
    char buf[4096];
    ssize_t n;
    while ((n = read(pipefd[0], buf, sizeof(buf))) > 0) [data appendBytes:buf length:n];
    close(pipefd[0]);
    int status = 0;
    waitpid(pid, &status, 0);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
}

@interface WARootListController : PSListController
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@end

@implementation WARootListController

- (UIColor *)accent { return [UIColor colorWithRed:0.13 green:0.77 blue:0.37 alpha:1.0]; }

- (BOOL)isOn {
    return [WAReadFile(@"state.txt") isEqualToString:@"on"]; // default OFF
}
- (NSString *)level {
    NSString *lv = WAReadFile(@"level.txt");
    NSArray *valid = @[@"light", @"normal", @"pro", @"pro++", @"ultimate"];
    return [valid containsObject:lv] ? lv : @"pro++";
}
- (NSString *)levelTitle:(NSString *)lv {
    NSDictionary *titles = @{@"light": @"Light", @"normal": @"Normal", @"pro": @"Pro",
                             @"pro++": @"Pro++", @"ultimate": @"Ultimate"};
    return titles[lv] ?: @"Pro++";
}
- (NSString *)count {
    NSString *c = WAReadFile(@"count.txt");
    return c.length ? c : @"-";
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
    sub.text = @"Local adblock · no remote DNS";
    sub.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    sub.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    [header addSubview:sub];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 112, w - 48, 26)];
    self.statusLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.statusLabel.textColor = UIColor.whiteColor;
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
    self.detailLabel.text = [NSString stringWithFormat:@"Level %@ · %@ domains blocked locally",
                             [self levelTitle:[self level]], [self count]];
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];

        PSSpecifier *group1 = [PSSpecifier preferenceSpecifierNamed:@"Protection"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group1 setProperty:@"You are in control: pick a level first, then turn Enabled on. Pro++ is strong like the HaGeZi DNS profile, memory-capped so iOS DNS stays alive." forKey:@"footerText"];
        [specs addObject:group1];

        PSSpecifier *level = [PSSpecifier preferenceSpecifierNamed:@"HaGeZi Level"
            target:self set:@selector(setLevel:specifier:) get:@selector(getLevel:)
            detail:NSClassFromString(@"PSListItemsController") cell:PSLinkListCell edit:nil];
        [level setProperty:@[@"light", @"normal", @"pro", @"pro++", @"ultimate"] forKey:@"validValues"];
        [level setProperty:@[@"Light (~160k)", @"Normal (~349k)", @"Pro (~420k, memory-capped)", @"Pro++ (~420k, strong, recommended)", @"Ultimate (~420k, most aggressive)"] forKey:@"validTitles"];
        [level setProperty:@"level" forKey:@"key"];
        [specs addObject:level];

        PSSpecifier *enabled = [PSSpecifier preferenceSpecifierNamed:@"Enabled"
            target:self set:@selector(setEnabled:specifier:) get:@selector(getEnabled:)
            detail:nil cell:PSSwitchCell edit:nil];
        [enabled setProperty:@"enabled" forKey:@"key"];
        [specs addObject:enabled];

        PSSpecifier *group2 = [PSSpecifier preferenceSpecifierNamed:@"List"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group2 setProperty:@"Update downloads the fresh HaGeZi list for your level and rebuilds locally. Do it once in a while. After toggling, close and reopen apps." forKey:@"footerText"];
        [specs addObject:group2];

        PSSpecifier *update = [PSSpecifier preferenceSpecifierNamed:@"Update Blocklist Now"
            target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
        update->action = @selector(updateTapped);
        [specs addObject:update];

        PSSpecifier *group3 = [PSSpecifier preferenceSpecifierNamed:@"Notes"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group3 setProperty:@"Facebook, Instagram, WhatsApp, Muse, Google, BankID, Swish, Klarna, PayPal and Apple stay whitelisted. If an app breaks, toggle off here or in Control Center. WardhereAdBlock 1.2.1" forKey:@"footerText"];
        [specs addObject:group3];

        _specifiers = [specs copy];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"WardhereAdBlock";
    self.navigationItem.title = @"WardhereAdBlock";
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

- (id)getEnabled:(PSSpecifier *)specifier {
    return @([self isOn]);
}

- (void)setEnabled:(id)value specifier:(PSSpecifier *)specifier {
    BOOL on = [value boolValue];
    WARunHelper(@[on ? @"on" : @"off"]); // synchronous: no switch bounce-back
    [self refreshHeader];
}

- (id)getLevel:(PSSpecifier *)specifier {
    return [self level];
}

- (void)setLevel:(id)value specifier:(PSSpecifier *)specifier {
    if (![value isKindOfClass:[NSString class]]) return;
    NSString *lv = value;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *out = WARunHelper(@[@"level", lv]);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshHeader];
            [self reloadSpecifiers];
            [self showResult:out.length ? out : @"Done. Turn Enabled on when ready."];
        });
    });
}

- (void)updateTapped {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *out = WARunHelper(@[@"update"]);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshHeader];
            [self reloadSpecifiers];
            [self showResult:out.length ? out : @"Done. Reopen apps."];
        });
    });
}

- (void)showResult:(NSString *)msg {
    if (msg.length > 600) msg = [[msg substringToIndex:600] stringByAppendingString:@"…"];
    UIAlertController *done = [UIAlertController alertControllerWithTitle:@"WardhereAdBlock"
        message:msg preferredStyle:UIAlertControllerStyleAlert];
    [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self;
    while (top.presentedViewController) top = top.presentedViewController;
    if (top.view.window) [top presentViewController:done animated:YES completion:nil];
}
@end

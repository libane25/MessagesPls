#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <spawn.h>
#import <sys/wait.h>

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
    pid_t pid = 0;
    int rc = posix_spawn(&pid, "/var/jb/usr/bin/wardhere-adblock-helper", &actions, NULL, argv, NULL);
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

- (NSDictionary *)currentStatus {
    NSString *out = WARunHelper(@[@"status"]);
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *line in [out componentsSeparatedByString:@"\n"]) {
        if ([line isEqualToString:@"ON"] || [line isEqualToString:@"OFF"]) d[@"state"] = line;
        else if ([line hasPrefix:@"level:"]) d[@"level"] = [[line substringFromIndex:6] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        else if ([line hasPrefix:@"blocked domains:"]) d[@"count"] = [[line substringFromIndex:16] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    if (!d[@"state"]) d[@"state"] = @"OFF";
    if (!d[@"level"]) d[@"level"] = @"Pro++ (pro++)";
    if (!d[@"count"]) d[@"count"] = @"-";
    return d;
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
    NSDictionary *s = [self currentStatus];
    BOOL on = [s[@"state"] isEqualToString:@"ON"];
    self.statusLabel.text = on ? @"●  Blocking ON" : @"○  Blocking OFF";
    self.statusLabel.textColor = on ? [self accent] : [UIColor colorWithWhite:1 alpha:0.6];
    self.detailLabel.text = [NSString stringWithFormat:@"Level %@ · %@ domains blocked locally", s[@"level"], s[@"count"]];
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        NSMutableArray *specs = [NSMutableArray array];

        PSSpecifier *group1 = [PSSpecifier preferenceSpecifierNamed:@"Protection"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group1 setProperty:@"Pro++ is recommended: strongest balance, like the HaGeZi DNS profile but fully local. Light only scored 49% on adblock tests." forKey:@"footerText"];
        [specs addObject:group1];

        PSSpecifier *enabled = [PSSpecifier preferenceSpecifierNamed:@"Enabled"
            target:self set:@selector(setEnabled:specifier:) get:@selector(getEnabled:)
            detail:nil cell:PSSwitchCell edit:nil];
        [enabled setProperty:@"enabled" forKey:@"key"];
        [specs addObject:enabled];

        PSSpecifier *level = [PSSpecifier preferenceSpecifierNamed:@"HaGeZi Level"
            target:self set:@selector(setLevel:specifier:) get:@selector(getLevel:)
            detail:NSClassFromString(@"PSListItemsController") cell:PSLinkListCell edit:nil];
        [level setProperty:@[@"light", @"normal", @"pro", @"pro++", @"ultimate"] forKey:@"validValues"];
        [level setProperty:@[@"Light (~160k, safest)", @"Normal (~349k)", @"Pro (~464k)", @"Pro++ (~510k, recommended)", @"Ultimate (~569k, most aggressive)"] forKey:@"validTitles"];
        [level setProperty:@"level" forKey:@"key"];
        [specs addObject:level];

        PSSpecifier *group2 = [PSSpecifier preferenceSpecifierNamed:@"List"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group2 setProperty:@"Update downloads the fresh HaGeZi list for your level and rebuilds locally. Do it once in a while. After changing level or toggling, close and reopen apps." forKey:@"footerText"];
        [specs addObject:group2];

        PSSpecifier *update = [PSSpecifier preferenceSpecifierNamed:@"Update Blocklist Now"
            target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
        [update setAction:@selector(updateTapped)];
        [specs addObject:update];

        PSSpecifier *group3 = [PSSpecifier preferenceSpecifierNamed:@"Notes"
            target:self set:nil get:nil detail:nil cell:PSGroupCell edit:nil];
        [group3 setProperty:@"BankID, Swish, Klarna, PayPal, Apple push/App Store stay whitelisted. Facebook/Instagram/YouTube core stays working; their ad/tracker domains are blocked. If an app breaks, switch level down or toggle off in Control Center. Remove any HaGeZi DNS profile in Settings > General > VPN & Device Management, otherwise remote DNS is still used. WardhereAdBlock 1.2.0" forKey:@"footerText"];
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
    return @([[self currentStatus][@"state"] isEqualToString:@"ON"]);
}

- (void)setEnabled:(id)value specifier:(PSSpecifier *)specifier {
    BOOL on = [value boolValue];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        WARunHelper(@[on ? @"on" : @"off"]);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshHeader];
            [self reloadSpecifiers];
        });
    });
}

- (id)getLevel:(PSSpecifier *)specifier {
    NSString *level = [self currentStatus][@"level"];
    NSRange open = [level rangeOfString:@"("];
    NSRange close = [level rangeOfString:@")"];
    if (open.location != NSNotFound && close.location != NSNotFound && close.location > open.location)
        return [level substringWithRange:NSMakeRange(open.location + 1, close.location - open.location - 1)];
    return @"pro++";
}

- (void)setLevel:(id)value specifier:(PSSpecifier *)specifier {
    [self runLongHelper:@[@"level", value] title:[NSString stringWithFormat:@"Switching to %@…", value]];
}

- (void)updateTapped {
    [self runLongHelper:@[@"update"] title:@"Updating blocklist…"];
}

- (void)runLongHelper:(NSArray *)args title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:@"Downloading and rebuilding locally. This can take a minute on Pro++/Ultimate."
        preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:alert animated:YES completion:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *out = WARunHelper(args);
        dispatch_async(dispatch_get_main_queue(), ^{
            [alert dismissViewControllerAnimated:YES completion:^{
                NSString *msg = out.length ? out : @"Done. Reopen apps.";
                if (msg.length > 600) msg = [[msg substringToIndex:600] stringByAppendingString:@"…"];
                UIAlertController *done = [UIAlertController alertControllerWithTitle:@"WardhereAdBlock"
                    message:msg preferredStyle:UIAlertControllerStyleAlert];
                [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:done animated:YES completion:nil];
                [self refreshHeader];
                [self reloadSpecifiers];
            }];
        });
    });
}
@end

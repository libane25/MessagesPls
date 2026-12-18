#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// EdlevoModern 3.0 — design language taken from the EdlevoNative SwiftUI
// prototype (design only, none of its logic): light, clean, native iOS.
// systemGroupedBackground page, white continuous-corner cards, accent-blue
// tint, large-title hierarchy, material nav/tab bars, hierarchical text.
// Manual ObjC swizzling only: NO CydiaSubstrate/ElleKit dependency, loads
// standalone inside the app bundle. UI only — no auth/backend/network changes.

static UIColor *EMAccent(void) { return [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0]; }
static BOOL EMDark(UIView *v) {
    return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}
static UIColor *EMPageBG(UIView *v) {
    if (@available(iOS 13.0, *)) return [UIColor systemGroupedBackgroundColor];
    return EMDark(v) ? [UIColor blackColor]
                     : [UIColor colorWithRed:0.949 green:0.949 blue:0.969 alpha:1.0];
}
static UIColor *EMCard(UIView *v) {
    if (@available(iOS 13.0, *)) return [UIColor secondarySystemGroupedBackgroundColor];
    return EMDark(v) ? [UIColor colorWithRed:0.11 green:0.11 blue:0.12 alpha:1.0]
                     : [UIColor whiteColor];
}
static UIColor *EMFieldBG(UIView *v) {
    if (@available(iOS 13.0, *)) return [UIColor tertiarySystemFillColor];
    return EMDark(v) ? [UIColor colorWithRed:0.16 green:0.16 blue:0.18 alpha:1.0]
                     : [UIColor colorWithRed:0.93 green:0.93 blue:0.95 alpha:1.0];
}
static UIColor *EMHairline(UIView *v) {
    if (@available(iOS 13.0, *)) return [UIColor separatorColor];
    return [UIColor colorWithWhite:EMDark(v) ? 1.0 : 0.0 alpha:0.12];
}
static UIColor *EMLabel(void) {
    if (@available(iOS 13.0, *)) return [UIColor labelColor];
    return [UIColor blackColor];
}
static UIColor *EMSecondary(void) {
    if (@available(iOS 13.0, *)) return [UIColor secondaryLabelColor];
    return [UIColor grayColor];
}

static void EMRound(UIView *v, CGFloat r) {
    v.layer.cornerRadius = r;
    if (@available(iOS 13.0, *)) v.layer.cornerCurve = kCACornerCurveContinuous;
}
static void EMSoftShadow(UIView *v) {
    v.layer.shadowColor = [UIColor blackColor].CGColor;
    v.layer.shadowOpacity = EMDark(v) ? 0.30f : 0.06f;
    v.layer.shadowRadius = 12;
    v.layer.shadowOffset = CGSizeMake(0, 4);
}

// ---------- Web content: clean grouped/card CSS, visual only ----------
static NSString *EMJS(void) {
    return @"(function(){"
    "var old=document.getElementById('edlevo-modern'); if(old) old.remove();"
    "var s=document.createElement('style'); s.id='edlevo-modern';"
    "s.textContent=["
    "'*{-webkit-tap-highlight-color:transparent}',"
    "'body{font-family:-apple-system,system-ui,sans-serif!important;-webkit-font-smoothing:antialiased;background:#f2f2f7!important;color:#000!important}',"
    "'@media (prefers-color-scheme:dark){body{background:#000!important;color:#fff!important}}',"
    "'header,nav,.header,.navbar,.topbar,[class*=header],[class*=Header]{background:rgba(249,249,249,.92)!important;-webkit-backdrop-filter:blur(20px)!important;backdrop-filter:blur(20px)!important;color:#000!important;border:none!important;border-bottom:.5px solid rgba(60,60,67,.18)!important;box-shadow:none!important}',"
    "'@media (prefers-color-scheme:dark){header,nav,.header,.navbar,.topbar,[class*=header],[class*=Header]{background:rgba(22,22,24,.92)!important;color:#fff!important;border-bottom-color:rgba(84,84,88,.4)!important}}',"
    "'h1{font-size:32px!important;font-weight:700!important;letter-spacing:-.02em!important}',"
    "'h2{font-size:22px!important;font-weight:700!important;letter-spacing:-.01em!important}',"
    "'h3{font-size:17px!important;font-weight:600!important}',"
    "'a{color:#007aff!important;font-weight:500!important;text-decoration:none!important}',"
    "'button,.btn,[class*=button],[class*=Button],input[type=submit]{background:#007aff!important;color:#fff!important;border:none!important;border-radius:14px!important;padding:13px 20px!important;font-weight:600!important;font-size:16px!important;box-shadow:none!important}',"
    "'input,select,textarea{background:rgba(118,118,128,.12)!important;border:none!important;border-radius:12px!important;padding:12px 14px!important;font-size:16px!important;color:#000!important;box-shadow:none!important}',"
    "'@media (prefers-color-scheme:dark){input,select,textarea{background:rgba(118,118,128,.24)!important;color:#fff!important}}',"
    "'[class*=card],[class*=Card],[class*=panel],[class*=Panel],[class*=tile],[class*=Tile],li{background:#fff!important;border:none!important;border-radius:20px!important;box-shadow:0 4px 16px rgba(0,0,0,.06)!important;margin-bottom:12px!important}',"
    "'@media (prefers-color-scheme:dark){[class*=card],[class*=Card],[class*=panel],[class*=Panel],[class*=tile],[class*=Tile],li{background:#1c1c1e!important;box-shadow:none!important}}',"
    "'img{border-radius:12px!important}',"
    "'::-webkit-scrollbar{display:none!important}'"
    "].join('');"
    "document.head.appendChild(s);"
    "if(!document.getElementById('edlevo-modern-pill')){"
    "var p=document.createElement('div');p.id='edlevo-modern-pill';p.textContent='Edlevo Modern';"
    "p.style.cssText='position:fixed;right:14px;bottom:18px;z-index:99999;background:#007aff;color:#fff;font:600 12px -apple-system,sans-serif;padding:7px 13px;border-radius:999px;box-shadow:0 4px 16px rgba(0,0,0,.18);pointer-events:none';"
    "document.body.appendChild(p);}"
    "})();";
}

static void EMInjectWeb(WKWebView *wv) {
    if (!wv) return;
    [wv evaluateJavaScript:EMJS() completionHandler:nil];
    for (NSNumber *d in @[@0.6, @1.6, @3.2]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [wv evaluateJavaScript:EMJS() completionHandler:nil]; });
    }
}

// ---------- Native styling ----------
static void EMStyleView(UIView *v);

static void EMStyleButton(UIButton *b) {
    if (b.bounds.size.width < 60 || b.bounds.size.height < 30) return;
    NSString *title = [b titleForState:UIControlStateNormal];
    if (!title.length && !b.currentImage) return;
    EMRound(b, 14);
    b.backgroundColor = EMAccent();
    b.layer.shadowOpacity = 0;
    b.layer.masksToBounds = YES;
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    if (b.titleLabel) b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    b.tintColor = [UIColor whiteColor];
}
static void EMStyleField(UIView *f) {
    EMRound(f, 12);
    f.backgroundColor = EMFieldBG(f);
    f.layer.borderWidth = 0;
    f.layer.masksToBounds = YES;
    if ([f isKindOfClass:[UITextField class]]) {
        UITextField *tf = (UITextField *)f;
        tf.font = [UIFont systemFontOfSize:16 weight:UIFontWeightRegular];
        tf.textColor = EMLabel();
        tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
        tf.leftViewMode = UITextFieldViewModeAlways;
    }
    if ([f isKindOfClass:[UISearchBar class]]) {
        UISearchBar *sb = (UISearchBar *)f;
        sb.backgroundImage = [[UIImage alloc] init];
        sb.tintColor = EMAccent();
    }
}
static void EMStyleCell(UITableViewCell *c) {
    c.backgroundColor = [UIColor clearColor];
    c.contentView.backgroundColor = EMCard(c);
    EMRound(c.contentView, 20);
    c.contentView.layer.masksToBounds = YES;
    c.contentView.layer.borderWidth = 0.5;
    c.contentView.layer.borderColor = EMHairline(c).CGColor;
    if (c.textLabel) {
        c.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        c.textLabel.textColor = EMLabel();
    }
    if (c.detailTextLabel) {
        c.detailTextLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
        c.detailTextLabel.textColor = EMSecondary();
    }
    if (c.imageView && c.imageView.image) {
        EMRound(c.imageView, 12);
        c.imageView.layer.masksToBounds = YES;
        c.imageView.backgroundColor = [EMAccent() colorWithAlphaComponent:0.12];
        c.imageView.tintColor = EMAccent();
    }
    c.selectionStyle = UITableViewCellSelectionStyleNone;
}

static void EMStyleView(UIView *v) {
    if (!v) return;
    if ([v isKindOfClass:[WKWebView class]]) { EMInjectWeb((WKWebView *)v); return; }
    if ([v isKindOfClass:[UIButton class]]) EMStyleButton((UIButton *)v);
    else if ([v isKindOfClass:[UITextField class]] || [v isKindOfClass:[UISearchBar class]]) EMStyleField(v);
    else if ([v isKindOfClass:[UITableViewCell class]]) EMStyleCell((UITableViewCell *)v);
    else if ([v isKindOfClass:[UICollectionViewCell class]]) {
        UICollectionViewCell *c = (UICollectionViewCell *)v;
        c.contentView.backgroundColor = EMCard(c);
        EMRound(c.contentView, 20);
        c.contentView.layer.masksToBounds = YES;
        c.contentView.layer.borderWidth = 0.5;
        c.contentView.layer.borderColor = EMHairline(c).CGColor;
        EMSoftShadow(c);
    } else if ([v isKindOfClass:[UITableView class]]) {
        UITableView *t = (UITableView *)v;
        t.backgroundColor = EMPageBG(v);
        t.separatorStyle = UITableViewCellSeparatorStyleNone;
        t.showsVerticalScrollIndicator = NO;
    } else if ([v isKindOfClass:[UICollectionView class]]) {
        ((UICollectionView *)v).backgroundColor = EMPageBG(v);
        ((UICollectionView *)v).showsVerticalScrollIndicator = NO;
    } else if ([v isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)v;
        CGFloat s = l.font.pointSize;
        if (s >= 28) l.font = [UIFont systemFontOfSize:32 weight:UIFontWeightBold];
        else if (s >= 20) l.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
        else if (s >= 17) l.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    } else if ([v isKindOfClass:[UIImageView class]] && v.bounds.size.width > 44) {
        EMRound(v, 12); v.layer.masksToBounds = YES;
    }
    for (UIView *sub in v.subviews) EMStyleView(sub);
}

static void EMStyleBars(UIViewController *vc) {
    UINavigationBar *nav = vc.navigationController.navigationBar;
    if (nav) {
        UINavigationBarAppearance *a = [[UINavigationBarAppearance alloc] init];
        [a configureWithDefaultBackground];
        a.titleTextAttributes = @{NSForegroundColorAttributeName: EMLabel(),
                                  NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]};
        a.largeTitleTextAttributes = @{NSForegroundColorAttributeName: EMLabel(),
                                       NSFontAttributeName: [UIFont systemFontOfSize:32 weight:UIFontWeightBold]};
        nav.standardAppearance = a;
        nav.scrollEdgeAppearance = a;
        nav.tintColor = EMAccent();
        nav.prefersLargeTitles = YES;
    }
    UITabBar *tab = vc.tabBarController.tabBar;
    if (tab) {
        UITabBarAppearance *a = [[UITabBarAppearance alloc] init];
        [a configureWithDefaultBackground];
        tab.standardAppearance = a;
        if (@available(iOS 15.0, *)) tab.scrollEdgeAppearance = a;
        tab.tintColor = EMAccent();
        if (@available(iOS 13.0, *)) tab.unselectedItemTintColor = [UIColor secondaryLabelColor];
    }
}

static void EMAddPill(UIView *host) {
    if (!host || [host viewWithTag:0xED1E70]) return;
    UILabel *pill = [[UILabel alloc] init];
    pill.tag = 0xED1E70;
    pill.text = @"  Edlevo Modern  ";
    pill.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    pill.textColor = [UIColor whiteColor];
    pill.textAlignment = NSTextAlignmentCenter;
    pill.backgroundColor = EMAccent();
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    EMRound(pill, 999);
    pill.layer.masksToBounds = YES;
    [host addSubview:pill];
    [NSLayoutConstraint activateConstraints:@[
        [pill.trailingAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.trailingAnchor constant:-14],
        [pill.bottomAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [pill.heightAnchor constraintEqualToConstant:28],
    ]];
}

// ---------- Swizzles ----------
static void EMSwizzle(Class cls, SEL orig, SEL repl) {
    Method o = class_getInstanceMethod(cls, orig);
    Method r = class_getInstanceMethod(cls, repl);
    if (o && r) method_exchangeImplementations(o, r);
}

@interface UIViewController (EdlevoModern)
- (void)em_viewDidAppear:(BOOL)animated;
@end
@implementation UIViewController (EdlevoModern)
- (void)em_viewDidAppear:(BOOL)animated {
    [self em_viewDidAppear:animated]; // original after exchange
    if ([self isKindOfClass:[UIAlertController class]]) return;
    self.view.backgroundColor = EMPageBG(self.view);
    EMStyleBars(self);
    EMStyleView(self.view);
    EMAddPill(self.view);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ EMStyleView(self.view); });
}
@end

@interface WKWebView (EdlevoModern)
- (void)em_didMoveToWindow;
@end
@implementation WKWebView (EdlevoModern)
- (void)em_didMoveToWindow {
    [self em_didMoveToWindow];
    if (self.window) EMInjectWeb(self);
}
@end

__attribute__((constructor))
static void EMInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        EMSwizzle([UIViewController class], @selector(viewDidAppear:), @selector(em_viewDidAppear:));
        EMSwizzle([WKWebView class], @selector(didMoveToWindow), @selector(em_didMoveToWindow));
        [[UINavigationBar appearance] setTintColor:EMAccent()];
        [[UISwitch appearance] setOnTintColor:EMAccent()];
        [[UIProgressView appearance] setProgressTintColor:EMAccent()];
        [[UISegmentedControl appearance] setSelectedSegmentTintColor:EMAccent()];
    });
}

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// EdlevoModern 2.0 — bold modern redesign for Edlevo (TrollStore IPA injection).
// Manual ObjC swizzling only: NO CydiaSubstrate/ElleKit dependency, so the
// dylib loads standalone inside the app bundle. UI only — no auth, backend,
// network, or credential changes.

static UIColor *EMAccent(void)  { return [UIColor colorWithRed:0.10 green:0.38 blue:0.98 alpha:1.0]; }
static UIColor *EMViolet(void)  { return [UIColor colorWithRed:0.45 green:0.25 blue:0.95 alpha:1.0]; }
static BOOL EMDark(UIView *v) {
    return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}
static UIColor *EMCard(UIView *v) {
    return EMDark(v) ? [UIColor colorWithRed:0.13 green:0.14 blue:0.20 alpha:1.0]
                     : [UIColor whiteColor];
}
static UIColor *EMPageBG(UIView *v) {
    return EMDark(v) ? [UIColor colorWithRed:0.05 green:0.06 blue:0.11 alpha:1.0]
                     : [UIColor colorWithRed:0.93 green:0.95 blue:1.00 alpha:1.0];
}

static const void *EMGradientKey = &EMGradientKey;
static const void *EMDoneKey = &EMDoneKey;

static void EMAddGradient(UIView *v, BOOL header) {
    CAGradientLayer *g = objc_getAssociatedObject(v, EMGradientKey);
    if (!g) {
        g = [CAGradientLayer layer];
        g.startPoint = CGPointMake(0, 0);
        g.endPoint = CGPointMake(1, 1);
        objc_setAssociatedObject(v, EMGradientKey, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [v.layer insertSublayer:g atIndex:0];
    }
    if (header) {
        g.colors = @[(id)[UIColor colorWithRed:0.08 green:0.30 blue:0.92 alpha:1].CGColor,
                     (id)EMViolet().CGColor];
    } else {
        g.colors = @[(id)EMAccent().CGColor, (id)EMViolet().CGColor];
    }
    g.frame = v.bounds;
    g.cornerRadius = v.layer.cornerRadius;
    if (@available(iOS 13.0, *)) g.cornerCurve = kCACornerCurveContinuous;
    g.masksToBounds = YES;
}

static void EMRound(UIView *v, CGFloat r) {
    v.layer.cornerRadius = r;
    if (@available(iOS 13.0, *)) v.layer.cornerCurve = kCACornerCurveContinuous;
}
static void EMShadow(UIView *v) {
    v.layer.shadowColor = [UIColor colorWithRed:0.10 green:0.25 blue:0.70 alpha:1].CGColor;
    v.layer.shadowOpacity = EMDark(v) ? 0.35 : 0.18;
    v.layer.shadowRadius = 14;
    v.layer.shadowOffset = CGSizeMake(0, 6);
    v.layer.masksToBounds = NO;
}

// ---------- Web content: bold visual-only CSS ----------
static NSString *EMJS(void) {
    return @"(function(){"
    "var old=document.getElementById('edlevo-modern'); if(old) old.remove();"
    "var s=document.createElement('style'); s.id='edlevo-modern';"
    "s.textContent=["
    "'*{-webkit-tap-highlight-color:transparent}',"
    "'body{font-family:-apple-system,system-ui,sans-serif!important;-webkit-font-smoothing:antialiased;background:linear-gradient(180deg,#e8efff 0,#f4f7ff 220px,#f7f9ff 100%)!important;color:#101828!important}',"
    "'@media (prefers-color-scheme:dark){body{background:linear-gradient(180deg,#131a3a 0,#0b0f22 240px,#0b0f22 100%)!important;color:#f2f5ff!important}}',"
    "'header,nav,.header,.navbar,.topbar,[class*=header],[class*=Header]{background:linear-gradient(120deg,#1450e6,#733ff2)!important;color:#fff!important;border:none!important;box-shadow:0 10px 30px rgba(30,70,220,.35)!important}',"
    "'header *,nav *,.header *,.navbar *{color:#fff!important}',"
    "'h1,h2,h3{font-weight:800!important;letter-spacing:-.02em!important}',"
    "'a{color:#1450e6!important;font-weight:600!important}',"
    "'button,.btn,[class*=button],[class*=Button],input[type=submit]{background:linear-gradient(120deg,#1a62f2,#733ff2)!important;color:#fff!important;border:none!important;border-radius:16px!important;padding:13px 20px!important;font-weight:700!important;font-size:16px!important;box-shadow:0 8px 22px rgba(40,80,230,.35)!important}',"
    "'input,select,textarea{background:#fff!important;border:1.5px solid rgba(30,80,220,.25)!important;border-radius:16px!important;padding:13px 16px!important;font-size:16px!important;box-shadow:0 4px 16px rgba(20,50,140,.08)!important;color:#101828!important}',"
    "'@media (prefers-color-scheme:dark){input,select,textarea{background:#1b2138!important;color:#f2f5ff!important;border-color:rgba(140,170,255,.35)!important}}',"
    "'[class*=card],[class*=Card],[class*=panel],[class*=Panel],[class*=tile],[class*=Tile],li{background:#fff!important;border:none!important;border-radius:20px!important;box-shadow:0 10px 28px rgba(20,50,140,.12)!important;margin-bottom:12px!important}',"
    "'@media (prefers-color-scheme:dark){[class*=card],[class*=Card],[class*=panel],[class*=Panel],[class*=tile],[class*=Tile],li{background:#171d33!important;box-shadow:0 10px 28px rgba(0,0,0,.45)!important}}',"
    "'img{border-radius:16px!important}',"
    "'::-webkit-scrollbar{display:none!important}'"
    "].join('');"
    "document.head.appendChild(s);"
    "if(!document.getElementById('edlevo-modern-pill')){"
    "var p=document.createElement('div');p.id='edlevo-modern-pill';p.textContent='Edlevo Modern';"
    "p.style.cssText='position:fixed;right:14px;bottom:18px;z-index:99999;background:linear-gradient(120deg,#1a62f2,#733ff2);color:#fff;font:700 12px -apple-system,sans-serif;padding:7px 13px;border-radius:999px;box-shadow:0 8px 22px rgba(40,80,230,.45);pointer-events:none';"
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
    EMRound(b, 18);
    EMAddGradient(b, NO);
    EMShadow(b);
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    if (b.titleLabel) b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    b.tintColor = [UIColor whiteColor];
}
static void EMStyleField(UIView *f) {
    EMRound(f, 16);
    f.backgroundColor = EMCard(f);
    f.layer.borderWidth = 1.5;
    f.layer.borderColor = [EMAccent() colorWithAlphaComponent:0.35].CGColor;
    f.layer.masksToBounds = YES;
    if ([f isKindOfClass:[UITextField class]]) {
        UITextField *tf = (UITextField *)f;
        tf.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 1)];
        tf.leftViewMode = UITextFieldViewModeAlways;
    }
}
static void EMStyleCell(UITableViewCell *c) {
    c.backgroundColor = [UIColor clearColor];
    c.contentView.backgroundColor = EMCard(c);
    EMRound(c.contentView, 18);
    c.contentView.layer.masksToBounds = YES;
    c.contentView.layer.borderWidth = 1;
    c.contentView.layer.borderColor = [EMAccent() colorWithAlphaComponent:0.14].CGColor;
    if (c.textLabel) c.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    if (c.detailTextLabel) c.detailTextLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
}

static void EMStyleView(UIView *v) {
    if (!v) return;
    if ([v isKindOfClass:[WKWebView class]]) { EMInjectWeb((WKWebView *)v); return; }
    if ([v isKindOfClass:[UIButton class]]) EMStyleButton((UIButton *)v);
    else if ([v isKindOfClass:[UITextField class]] || [v isKindOfClass:[UISearchBar class]]) EMStyleField(v);
    else if ([v isKindOfClass:[UITableViewCell class]]) EMStyleCell((UITableViewCell *)v);
    else if ([v isKindOfClass:[UITableView class]]) {
        UITableView *t = (UITableView *)v;
        t.backgroundColor = EMPageBG(v);
        t.separatorStyle = UITableViewCellSeparatorStyleNone;
        t.showsVerticalScrollIndicator = NO;
    } else if ([v isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)v;
        if (l.font.pointSize >= 19)
            l.font = [UIFont systemFontOfSize:l.font.pointSize + 2 weight:UIFontWeightHeavy];
    } else if ([v isKindOfClass:[UIImageView class]] && v.bounds.size.width > 44) {
        EMRound(v, 16); v.layer.masksToBounds = YES;
    }
    for (UIView *sub in v.subviews) EMStyleView(sub);
}

static void EMStyleBars(UIViewController *vc) {
    UINavigationBar *nav = vc.navigationController.navigationBar;
    if (nav) {
        UINavigationBarAppearance *a = [[UINavigationBarAppearance alloc] init];
        [a configureWithOpaqueBackground];
        a.backgroundColor = [UIColor colorWithRed:0.08 green:0.30 blue:0.92 alpha:1];
        a.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor],
                                  NSFontAttributeName: [UIFont systemFontOfSize:18 weight:UIFontWeightBold]};
        a.largeTitleTextAttributes = @{NSForegroundColorAttributeName: [UIColor whiteColor],
                                       NSFontAttributeName: [UIFont systemFontOfSize:32 weight:UIFontWeightHeavy]};
        nav.standardAppearance = a;
        nav.scrollEdgeAppearance = a;
        nav.tintColor = [UIColor whiteColor];
        nav.prefersLargeTitles = YES;
    }
    UITabBar *tab = vc.tabBarController.tabBar;
    if (tab) {
        UITabBarAppearance *a = [[UITabBarAppearance alloc] init];
        [a configureWithOpaqueBackground];
        a.backgroundColor = EMCard(tab);
        tab.standardAppearance = a;
        if (@available(iOS 15.0, *)) tab.scrollEdgeAppearance = a;
        tab.tintColor = EMAccent();
    }
}

static void EMAddPill(UIView *host) {
    if (!host || [host viewWithTag:0xED1E70]) return;
    UILabel *pill = [[UILabel alloc] init];
    pill.tag = 0xED1E70;
    pill.text = @"  Edlevo Modern  ";
    pill.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    pill.textColor = [UIColor whiteColor];
    pill.textAlignment = NSTextAlignmentCenter;
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    EMRound(pill, 999);
    pill.layer.masksToBounds = YES;
    [host addSubview:pill];
    EMAddGradient(pill, NO);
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

@interface UIView (EdlevoModern)
- (void)em_layoutSubviews;
@end
@implementation UIView (EdlevoModern)
- (void)em_layoutSubviews {
    [self em_layoutSubviews];
    CAGradientLayer *g = objc_getAssociatedObject(self, EMGradientKey);
    if (g) { g.frame = self.bounds; g.cornerRadius = self.layer.cornerRadius; }
}
@end

__attribute__((constructor))
static void EMInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        EMSwizzle([UIViewController class], @selector(viewDidAppear:), @selector(em_viewDidAppear:));
        EMSwizzle([WKWebView class], @selector(didMoveToWindow), @selector(em_didMoveToWindow));
        EMSwizzle([UIView class], @selector(layoutSubviews), @selector(em_layoutSubviews));
        [[UINavigationBar appearance] setTintColor:[UIColor whiteColor]];
        [[UISwitch appearance] setOnTintColor:EMAccent()];
        [[UIProgressView appearance] setProgressTintColor:EMAccent()];
        [[UISegmentedControl appearance] setSelectedSegmentTintColor:EMAccent()];
    });
}

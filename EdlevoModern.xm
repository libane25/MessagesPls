#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// EdlevoModern 1.0.0 — very modern iOS 17 look for Edlevo.
// UI/smoothness only. No auth, backend, network, or credential changes.
// Generic UIKit + visual-only WKWebView CSS. Event-driven, no polling.

static UIColor *EMAccent(void) {
    return [UIColor colorWithRed:0.13 green:0.42 blue:0.95 alpha:1.0];
}
static UIColor *EMCardBG(void) {
    if (@available(iOS 13.0, *)) return [UIColor secondarySystemGroupedBackgroundColor];
    return [UIColor whiteColor];
}
static UIColor *EMHairline(void) {
    if (@available(iOS 13.0, *)) return [UIColor separatorColor];
    return [UIColor colorWithWhite:0.85 alpha:1.0];
}

static const void *EMStyledKey = &EMStyledKey;
static BOOL EMAlreadyStyled(id obj, NSString *tag) {
    NSMutableSet *set = objc_getAssociatedObject(obj, EMStyledKey);
    if (!set) {
        set = [NSMutableSet set];
        objc_setAssociatedObject(obj, EMStyledKey, set, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if ([set containsObject:tag]) return YES;
    [set addObject:tag];
    return NO;
}

static void EMRound(UIView *v, CGFloat radius) {
    if (!v) return;
    if (fabs(v.layer.cornerRadius - radius) > 0.5) v.layer.cornerRadius = radius;
    if (@available(iOS 13.0, *)) v.layer.cornerCurve = kCACornerCurveContinuous;
}

// ---------- Web content: visual-only CSS ----------
static NSString *EMWebCSS(void) {
    return @"(function(){if(document.getElementById('edlevo-modern'))return;"
      "var s=document.createElement('style');s.id='edlevo-modern';"
      "s.textContent=["
      "'*{-webkit-tap-highlight-color:transparent}',"
      "'body{font-family:-apple-system,system-ui,sans-serif!important;-webkit-font-smoothing:antialiased}',"
      "'button,input,select,textarea{border-radius:14px!important;transition:all .15s ease!important}',"
      "'button{box-shadow:0 4px 14px rgba(20,60,140,.14)!important;font-weight:600!important}',"
      "'input,select,textarea{border:1px solid rgba(120,130,150,.28)!important;padding:10px 14px!important;box-shadow:none!important}',"
      "'img{border-radius:14px!important}',"
      "'[class*=card i],[class*=Card],[class*=panel i],[class*=Panel],[class*=tile i],[class*=Tile]{border-radius:18px!important;box-shadow:0 6px 22px rgba(15,35,80,.09)!important;border:1px solid rgba(120,130,150,.14)!important}',"
      "'a{transition:opacity .15s ease!important}',"
      "'::-webkit-scrollbar{display:none!important;width:0!important;height:0!important}'"
      "].join('');"
      "(document.head||document.documentElement).appendChild(s);})();";
}

static void EMStyleWebView(WKWebView *wv) {
    if (!wv) return;
    wv.scrollView.decelerationRate = UIScrollViewDecelerationRateNormal;
    wv.scrollView.showsVerticalScrollIndicator = NO;
    wv.scrollView.showsHorizontalScrollIndicator = NO;
    wv.scrollView.delaysContentTouches = NO;
    wv.opaque = YES;
    // Inject once now and once shortly after appear (page may still be
    // loading). Event-driven only; the CSS itself is idempotent.
    [wv evaluateJavaScript:EMWebCSS() completionHandler:nil];
    __weak WKWebView *weakWV = wv;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [weakWV evaluateJavaScript:EMWebCSS() completionHandler:nil];
    });
}

static void EMWalkAndStyle(UIView *view, int depth) {
    if (!view || depth > 14) return;
    if ([view isKindOfClass:[WKWebView class]]) {
        EMStyleWebView((WKWebView *)view);
        return; // do not walk into web internals
    }
    for (UIView *sub in view.subviews) EMWalkAndStyle(sub, depth + 1);
}

// ---------- Short, smooth animations ----------
%hook UIView
+ (void)animateWithDuration:(NSTimeInterval)duration
                      delay:(NSTimeInterval)delay
                    options:(UIViewAnimationOptions)options
                 animations:(void (^)(void))animations
                 completion:(void (^)(BOOL))completion {
    NSTimeInterval d = duration;
    if (d > 0.28) d = 0.28;          // cap heavy/slow animations
    if (d > 0 && d < 0.12) d = 0.12; // avoid jarring snaps
    %orig(d, delay, options | UIViewAnimationOptionAllowUserInteraction,
          animations, completion);
}
%end

// ---------- View controllers / windows ----------
%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    self.view.tintColor = EMAccent();
    if (self.navigationController) {
        self.navigationController.navigationBar.tintColor = EMAccent();
    }
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    EMWalkAndStyle(self.view, 0);
}
%end

%hook UIWindow
- (void)didMoveToWindow {
    %orig;
    self.tintColor = EMAccent();
}
%end

// ---------- Navigation / tab bars: refined material ----------
%hook UINavigationBar
- (void)layoutSubviews {
    %orig;
    if (EMAlreadyStyled(self, @"nav")) return;
    self.tintColor = EMAccent();
    self.prefersLargeTitles = NO;
    if (@available(iOS 13.0, *)) {
        UINavigationBarAppearance *a = [[UINavigationBarAppearance alloc] init];
        [a configureWithDefaultBackground];
        a.shadowColor = [UIColor clearColor];
        a.titleTextAttributes = @{
            NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName: [UIColor labelColor]
        };
        self.standardAppearance = a;
        self.scrollEdgeAppearance = a;
        self.compactAppearance = a;
    }
}
%end

%hook UITabBar
- (void)layoutSubviews {
    %orig;
    if (EMAlreadyStyled(self, @"tab")) return;
    self.tintColor = EMAccent();
    if (@available(iOS 13.0, *)) {
        UITabBarAppearance *a = [[UITabBarAppearance alloc] init];
        [a configureWithDefaultBackground];
        a.shadowColor = [UIColor clearColor];
        self.standardAppearance = a;
        if (@available(iOS 15.0, *)) self.scrollEdgeAppearance = a;
    }
}
%end

// ---------- Buttons: large radius, semibold, soft presence ----------
%hook UIButton
- (void)layoutSubviews {
    %orig;
    CGFloat h = CGRectGetHeight(self.bounds);
    if (h < 30) return;
    EMRound(self, h >= 44 ? 16.0 : 12.0);
    self.clipsToBounds = YES;
    if (self.titleLabel && !EMAlreadyStyled(self, @"btnfont")) {
        UIFont *f = self.titleLabel.font;
        if (f) self.titleLabel.font = [UIFont systemFontOfSize:f.pointSize
                                                         weight:UIFontWeightSemibold];
    }
}
%end

// ---------- Text fields / search: modern filled fields ----------
%hook UITextField
- (void)layoutSubviews {
    %orig;
    if (CGRectGetHeight(self.bounds) < 30) return;
    EMRound(self, 14.0);
    self.clipsToBounds = YES;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = EMHairline().CGColor;
    if (!self.backgroundColor || [self.backgroundColor isEqual:[UIColor whiteColor]]) {
        self.backgroundColor = EMCardBG();
    }
    if (!self.leftView && !EMAlreadyStyled(self, @"pad")) {
        UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
        pad.userInteractionEnabled = NO;
        self.leftView = pad;
        self.leftViewMode = UITextFieldViewModeAlways;
    }
}
%end

%hook UISearchBar
- (void)layoutSubviews {
    %orig;
    self.tintColor = EMAccent();
    if (@available(iOS 13.0, *)) {
        UITextField *field = self.searchTextField;
        if (field) {
            EMRound(field, 14.0);
            field.clipsToBounds = YES;
            field.backgroundColor = EMCardBG();
        }
    }
}
%end

// ---------- Tables / collections: clean cards + separators ----------
%hook UITableView
- (void)didMoveToWindow {
    %orig;
    if (EMAlreadyStyled(self, @"table")) return;
    self.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    self.separatorColor = EMHairline();
    self.showsVerticalScrollIndicator = NO;
    self.delaysContentTouches = NO;
    self.decelerationRate = UIScrollViewDecelerationRateNormal;
}
%end

%hook UITableViewCell
- (void)layoutSubviews {
    %orig;
    self.separatorInset = UIEdgeInsetsMake(0, 16, 0, 16);
    if (self.imageView && CGRectGetWidth(self.imageView.bounds) > 28) {
        EMRound(self.imageView, 10.0);
        self.imageView.clipsToBounds = YES;
    }
    if (self.textLabel && !EMAlreadyStyled(self, @"cellfont")) {
        UIFont *f = self.textLabel.font;
        if (f && f.pointSize >= 15) {
            self.textLabel.font = [UIFont systemFontOfSize:f.pointSize
                                                     weight:UIFontWeightMedium];
        }
    }
}
%end

%hook UICollectionViewCell
- (void)layoutSubviews {
    %orig;
    EMRound(self.contentView, 18.0);
    self.contentView.clipsToBounds = YES;
    self.contentView.layer.borderWidth = 0.5;
    self.contentView.layer.borderColor = EMHairline().CGColor;
}
%end

// ---------- Images: rounded, only sizable ones ----------
%hook UIImageView
- (void)layoutSubviews {
    %orig;
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w >= 56 && h >= 56 && ![self.superview isKindOfClass:[UIButton class]]) {
        EMRound(self, 14.0);
        self.clipsToBounds = YES;
    }
}
%end

// ---------- Scroll feel ----------
%hook UIScrollView
- (void)didMoveToWindow {
    %orig;
    self.decelerationRate = UIScrollViewDecelerationRateNormal;
    self.delaysContentTouches = NO;
}
%end

// ---------- Segmented / switch / progress accents ----------
%hook UISegmentedControl
- (void)layoutSubviews {
    %orig;
    EMRound(self, 12.0);
    self.clipsToBounds = YES;
    if (@available(iOS 13.0, *)) self.selectedSegmentTintColor = EMAccent();
}
%end

%hook UISwitch
- (void)didMoveToWindow {
    %orig;
    self.onTintColor = EMAccent();
}
%end

%hook UIProgressView
- (void)didMoveToWindow {
    %orig;
    self.progressTintColor = EMAccent();
    EMRound(self, 3.0);
    self.clipsToBounds = YES;
}
%end

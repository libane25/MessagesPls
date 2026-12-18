#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// EdlevoModern fix3 - CONSERVATIVE, functionality first.
// fix2 broke search/login with a blank screen: it recursively restyled every
// subview, overrode the root view background, restyled/clipped cells, replaced
// search/text-field leftView and layout, injected WKWebView CSS into the login
// page, and added an overlay pill. All of that is REMOVED here.
//
// fix3 does appearance-proxy tinting ONLY:
// - accent tint on navigation bar / tab bar / bar buttons
// - accent tint on switch, slider, progress, segmented control, page control
// - default (system material) nav/tab bar backgrounds, semibold nav title
// No swizzles. No view traversal. No background overrides. No cell, label,
// button layout, search-field or text-field changes. No web CSS. No overlay.
// Customer selector, search and login run exactly like the original app.

static UIColor *EMAccent(void) {
    return [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0];
}

__attribute__((constructor))
static void EMInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIColor *accent = EMAccent();

        UINavigationBar *nav = [UINavigationBar appearance];
        nav.tintColor = accent;
        if (@available(iOS 13.0, *)) {
            UINavigationBarAppearance *a = [[UINavigationBarAppearance alloc] init];
            [a configureWithDefaultBackground];
            a.titleTextAttributes = @{
                NSFontAttributeName: [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]
            };
            nav.standardAppearance = a;
            nav.scrollEdgeAppearance = a;
            nav.compactAppearance = a;
        }

        UITabBar *tab = [UITabBar appearance];
        tab.tintColor = accent;
        if (@available(iOS 13.0, *)) {
            UITabBarAppearance *a = [[UITabBarAppearance alloc] init];
            [a configureWithDefaultBackground];
            tab.standardAppearance = a;
            if (@available(iOS 15.0, *)) tab.scrollEdgeAppearance = a;
        }

        [[UIBarButtonItem appearance] setTintColor:accent];
        [[UISwitch appearance] setOnTintColor:accent];
        [[UISlider appearance] setMinimumTrackTintColor:accent];
        [[UIProgressView appearance] setProgressTintColor:accent];
        [[UISegmentedControl appearance] setSelectedSegmentTintColor:accent];
        [[UIPageControl appearance] setCurrentPageIndicatorTintColor:accent];
        [[UIButton appearance] setTintColor:accent];
    });
}

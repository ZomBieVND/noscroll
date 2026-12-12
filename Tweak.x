#import <UIKit/UIKit.h>

// LOG_CLASSES = 1 : nút LOG để dò class (dùng lúc cần tìm lại class).
// LOG_CLASSES = 0 : nút nhỏ "AS ON/OFF" để bật/tắt chặn tự kéo xuống ngay trong app.
#define LOG_CLASSES 0
#define CHAT_CLASS @"DCDTableView"

static BOOL gBlockEnabled = YES;
static UIWindow *gWindow;
static UIButton *gButton;

#if LOG_CLASSES
static NSMutableDictionary<NSString *, NSMutableDictionary *> *gStats;

static NSString *report(NSUInteger limit) {
    if (!gStats.count) {
        return @"(chưa có dữ liệu - để tin nhắn chạy trong khung chat rồi bấm lại)";
    }
    NSArray *keys = [gStats keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"n"] compare:a[@"n"]];
    }];
    NSMutableString *s = [NSMutableString string];
    NSUInteger i = 0;
    for (NSString *k in keys) {
        if (i++ >= limit) break;
        NSDictionary *e = gStats[k];
        [s appendFormat:@"%@ x%@\n  %@\n  size %@\n", k, e[@"n"], e[@"chain"], e[@"size"]];
    }
    return s;
}
#endif

static BOOL shouldBlock(UIScrollView *sv) {
    BOOL userScrolling = sv.isTracking || sv.isDragging || sv.isDecelerating;
    if (userScrolling) return NO;
    NSString *name = NSStringFromClass([sv class]);

#if LOG_CLASSES
    if (sv.bounds.size.height > 200) {
        if (!gStats) gStats = [NSMutableDictionary new];
        NSMutableDictionary *e = gStats[name];
        if (!e) {
            NSMutableArray *chain = [NSMutableArray array];
            Class c = [sv class];
            while (c && c != [UIScrollView class]) {
                [chain addObject:NSStringFromClass(c)];
                c = [c superclass];
            }
            [chain addObject:@"UIScrollView"];
            e = [@{@"n": @0,
                   @"chain": [chain componentsJoinedByString:@" > "],
                   @"size": [NSString stringWithFormat:@"%.0fx%.0f", sv.bounds.size.width, sv.bounds.size.height]} mutableCopy];
            gStats[name] = e;
        }
        e[@"n"] = @([e[@"n"] integerValue] + 1);
    }
#endif

    return gBlockEnabled && [name isEqualToString:CHAT_CLASS];
}

%hook UIScrollView

- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    if (shouldBlock(self)) return;
    %orig;
}

- (void)setContentOffset:(CGPoint)offset {
    if (shouldBlock(self)) return;
    %orig;
}

%end

// Cửa sổ nổi, chỉ nhận chạm ở nút, còn lại cho xuyên xuống Discord
@interface NASWindow : UIWindow
@end
@implementation NASWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    return (v == self || v == self.rootViewController.view) ? nil : v;
}
@end

@interface NASHelper : NSObject
@end
@implementation NASHelper

+ (void)refreshButton {
#if !LOG_CLASSES
    [gButton setTitle:(gBlockEnabled ? @"AS ON" : @"AS OFF") forState:UIControlStateNormal];
    gButton.backgroundColor = gBlockEnabled
        ? [UIColor colorWithRed:0.1 green:0.6 blue:0.2 alpha:0.9]
        : [UIColor colorWithRed:0.5 green:0.5 blue:0.5 alpha:0.9];
#endif
}

+ (void)pan:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    CGPoint t = [g translationInView:v.superview];
    v.center = CGPointMake(v.center.x + t.x, v.center.y + t.y);
    [g setTranslation:CGPointZero inView:v.superview];
}

+ (void)tap {
#if LOG_CLASSES
    UIViewController *vc = gWindow.rootViewController;
    if (vc.presentedViewController) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"NoAutoScroll log"
                                                               message:report(6)
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Copy" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        UIPasteboard.generalPasteboard.string = report(30);
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Clear" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        [gStats removeAllObjects];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
#else
    gBlockEnabled = !gBlockEnabled;
    [self refreshButton];
#endif
}

@end

static void setupOverlay(int tries) {
    if (gWindow) return;

    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]] &&
            s.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)s;
            break;
        }
    }
    if (!scene) {
        if (tries > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ setupOverlay(tries - 1); });
        }
        return;
    }

    NASWindow *w = [[NASWindow alloc] initWithWindowScene:scene];
    w.windowLevel = UIWindowLevelAlert + 100;
    w.backgroundColor = UIColor.clearColor;

    UIViewController *vc = [UIViewController new];
    vc.view.backgroundColor = UIColor.clearColor;
    w.rootViewController = vc;

    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(12, 120, 64, 30);
    b.layer.cornerRadius = 8;
    b.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
#if LOG_CLASSES
    b.backgroundColor = [UIColor colorWithRed:0.9 green:0.2 blue:0.2 alpha:0.9];
    [b setTitle:@"LOG" forState:UIControlStateNormal];
#endif
    [b addTarget:[NASHelper class] action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
    [b addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:[NASHelper class] action:@selector(pan:)]];
    [vc.view addSubview:b];

    w.hidden = NO;
    gWindow = w;
    gButton = b;
    [NASHelper refreshButton];
}

%ctor {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *n) {
        setupOverlay(10);
    }];
}

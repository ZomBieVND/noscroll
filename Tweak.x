#import <UIKit/UIKit.h>

// LOG_CLASSES = 1 : nút LOG đỏ để dò xem Discord cuộn bằng hàm nào (và vẫn chặn như bình thường).
// LOG_CLASSES = 0 : chạy bình thường.
#define LOG_CLASSES 0

// SHOW_BUTTON = 1 : hiện nút nổi AS ON/OFF.
// SHOW_BUTTON = 0 : ẩn nút, bật/tắt bằng cách CHẠM 2 LẦN BẰNG 3 NGÓN (có thông báo nhỏ hiện lên).
#define SHOW_BUTTON 0

#define CHAT_CLASS @"DCDTableView"

static BOOL gBlockEnabled = YES;
static UIWindow *gWindow;
static UIButton *gButton;
static UILabel *gToast;

static BOOL isChat(UIScrollView *sv) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(CHAT_CLASS); });
    return cls && [sv isKindOfClass:cls];
}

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

static BOOL shouldBlock(UIScrollView *sv, const char *tag) {
    BOOL userScrolling = sv.isTracking || sv.isDragging || sv.isDecelerating;
    if (userScrolling) return NO;

#if LOG_CLASSES
    if (sv.bounds.size.height > 200) {
        if (!gStats) gStats = [NSMutableDictionary new];
        NSString *key = [NSString stringWithFormat:@"%@ [%s]", NSStringFromClass([sv class]), tag];
        NSMutableDictionary *e = gStats[key];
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
            gStats[key] = e;
        }
        e[@"n"] = @([e[@"n"] integerValue] + 1);
    }
#endif

    return gBlockEnabled && isChat(sv);
}

%hook UIScrollView

- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    if (shouldBlock(self, "setContentOffset:animated:")) return;
    %orig;
}

- (void)setContentOffset:(CGPoint)offset {
    if (shouldBlock(self, "setContentOffset:")) return;
    %orig;
}

// Một số đường cuộn của UIKit đổi thẳng bounds.origin, giữ nguyên vị trí cuộn nhưng vẫn cho đổi kích thước
- (void)setBounds:(CGRect)b {
    if (shouldBlock(self, "setBounds:")) {
        b.origin = self.bounds.origin;
    }
    %orig(b);
}

- (void)scrollRectToVisible:(CGRect)rect animated:(BOOL)animated {
    if (shouldBlock(self, "scrollRectToVisible:")) return;
    %orig;
}

%end

%hook UITableView

- (void)scrollToRowAtIndexPath:(NSIndexPath *)ip atScrollPosition:(UITableViewScrollPosition)pos animated:(BOOL)animated {
    if (shouldBlock(self, "scrollToRow:")) return;
    %orig;
}

%end

// ---------- Giao diện nổi ----------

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

+ (void)showToast:(NSString *)text {
    gToast.text = text;
    [gToast.layer removeAllAnimations];
    gToast.alpha = 1;
    [UIView animateWithDuration:0.4 delay:1.2 options:0 animations:^{ gToast.alpha = 0; } completion:nil];
}

+ (void)toggle {
    gBlockEnabled = !gBlockEnabled;
    [[NSUserDefaults standardUserDefaults] setBool:gBlockEnabled forKey:@"NAS_enabled"];
    [self refreshButton];
    [self showToast:(gBlockEnabled ? @"Chặn tự kéo xuống: BẬT" : @"Chặn tự kéo xuống: TẮT")];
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
    [self toggle];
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

    // Thông báo nhỏ khi bật/tắt
    UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 240, 34)];
    t.center = CGPointMake(scene.coordinateSpace.bounds.size.width / 2, 100);
    t.textAlignment = NSTextAlignmentCenter;
    t.font = [UIFont boldSystemFontOfSize:13];
    t.textColor = UIColor.whiteColor;
    t.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    t.layer.cornerRadius = 10;
    t.clipsToBounds = YES;
    t.alpha = 0;
    [vc.view addSubview:t];
    gToast = t;

#if LOG_CLASSES || SHOW_BUTTON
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
    gButton = b;
#endif

    w.hidden = NO;
    gWindow = w;
    [NASHelper refreshButton];

    // Cử chỉ: chạm 2 lần bằng 3 ngón để bật/tắt (gắn lên cửa sổ chính của Discord)
    for (UIWindow *kw in scene.windows) {
        if (kw != w) {
            UITapGestureRecognizer *g = [[UITapGestureRecognizer alloc] initWithTarget:[NASHelper class] action:@selector(toggle)];
            g.numberOfTouchesRequired = 3;
            g.numberOfTapsRequired = 2;
            g.cancelsTouchesInView = NO;
            [kw addGestureRecognizer:g];
            break;
        }
    }
}

%ctor {
    id saved = [[NSUserDefaults standardUserDefaults] objectForKey:@"NAS_enabled"];
    gBlockEnabled = saved ? [saved boolValue] : YES;

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *n) {
        setupOverlay(10);
    }];
}
